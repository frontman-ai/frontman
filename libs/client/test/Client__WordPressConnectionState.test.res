open Vitest

module Reducer = Client__State__StateReducer
module Protocol = Client__State__Protocol
module Initialization = Client__State__Initialization
module WordPressEffects = Client__State__WordPressEffects

afterEach(() => Client__EmbeddedAuth.clearToken())

let reduce = (state, action) => Reducer.next(state, action)->Pair.first
let completion = (
  requestId,
  result,
  ~credentialRisk=false,
) => Protocol.WordPressConnectionCompletion({requestId, result, credentialRisk})
let checked = connected => {
  let connection: Protocol.wordPressConnection = {connected, enabled: true}
  Ok(connection)
}

test("stale completions cannot replace a linking or linked status", t => {
  let state = {
    ...Initialization.defaultState,
    wordPressConnectionRequestId: 2,
    wordPressConnectionStatus: WordPressLinking,
  }
  let state = reduce(state, completion(1, checked(false)))
  t->expect(state.wordPressConnectionStatus)->Expect.toEqual(Client__State__Types.WordPressLinking)
  let state = reduce(state, completion(2, checked(true)))
  let state = reduce(state, completion(1, Error(WordPressRequestFailed("Old failure"))))
  t
  ->expect(state.wordPressConnectionStatus)
  ->Expect.toEqual(Client__State__Types.WordPressLinked({enabled: true}))
})

test("completion preserves credential risk and authenticates only the current account", t => {
  [
    (Some("account-b"), Protocol.WordPressRequestFailed("Old failure"), true),
    (None, WordPressRequestFailed("Old failure"), true),
    (Some("account-b"), WordPressRequestFailed("Old failure"), false),
    (Some("account-b"), WordPressAuthRequired, false),
    (Some("account-a"), WordPressAuthRequired, false),
  ]->Array.forEach(((nextToken, error, credentialRisk)) => {
    Client__EmbeddedAuth.saveToken("account-a")
    let token = Client__EmbeddedAuth.loadToken()
    switch nextToken {
    | Some(token) => Client__EmbeddedAuth.saveToken(token)
    | None => Client__EmbeddedAuth.clearToken()
    }
    let current = nextToken == token
    let state = ref({
      ...Initialization.defaultState,
      wordPressConnectionRequestId: 1,
      wordPressConnectionStatus: WordPressChecking,
    })
    let required = ref(false)
    WordPressEffects.completeWordPressRequest(
      action => {
        switch action {
        | Protocol.ConnectionAction(RequireAuthentication) => required := true
        | _ => ()
        }
        state := reduce(state.contents, action)
      },
      token,
      1,
      Error(error),
      ~credentialRisk,
    )
    t->expect(state.contents.wordPressCredentialWarning)->Expect.toBe(credentialRisk)
    t->expect(required.contents)->Expect.toBe(current)
    t->expect(Client__EmbeddedAuth.loadToken())->Expect.toEqual(current ? None : nextToken)
    t
    ->expect(state.contents.wordPressConnectionStatus)
    ->Expect.toEqual(
      Client__State__Types.WordPressConnectionFailed(
        current
          ? "Your Frontman session expired. Sign in again."
          : "Frontman sign-in changed. Check again.",
      ),
    )
  })
})

test("reset retains mutation identity and never publishes its stale snapshot", t => {
  [
    Client__State__Types.WordPressLinking,
    WordPressUpdatingAccess({enabled: true}),
  ]->Array.forEach(status => {
    let state = {
      ...Initialization.defaultState,
      wordPressConnectionRequestId: 1,
      wordPressConnectionStatus: status,
      wordPressPendingMutation: Some(1),
      wordPressAssistantArrival: true,
    }
    let state = reduce(state, ConnectionAction(Dispose))
    t->expect(state.wordPressConnectionRequestId)->Expect.toBe(2)
    t->expect(state.wordPressPendingMutation)->Expect.toEqual(Some(1))
    t->expect(state.wordPressAssistantArrival)->Expect.toBe(true)
    t->expect(state.settingsModalTab)->Expect.toEqual(None)
    let state = reduce(state, completion(2, Error(WordPressRequestFailed("unrelated"))))
    t->expect(state.wordPressPendingMutation)->Expect.toEqual(Some(1))
    let (state, effects) = Reducer.next(state, completion(1, checked(true), ~credentialRisk=true))
    t->expect(effects)->Expect.toEqual([])
    t->expect(state.wordPressPendingMutation)->Expect.toEqual(None)
    t->expect(state.wordPressCredentialWarning)->Expect.toBe(true)
    t
    ->expect(state.wordPressConnectionStatus)
    ->Expect.toEqual(Client__State__Types.WordPressNotChecked)
  })
})

test("only definitive approval rejections clear credential risk", t => {
  [
    (Some("frontman_invalid_nonce"), None, false),
    (Some("frontman_password_creation_failed"), None, false),
    (None, None, true),
    (Some("unknown_failure"), None, true),
    (Some("frontman_invalid_nonce"), Some(true), true),
    (None, Some(false), false),
  ]->Array.forEach(((code, credential_created, risk)) =>
    t
    ->expect(
      Client__State__Types.wordPressCredentialRisk({error: "Rejected", code, credential_created}),
    )
    ->Expect.toBe(risk)
  )
})

let waitingForSignIn = () => {
  let controller = WebAPI.AbortController.make()
  let connection: Client__ConnectionReducer.state = {
    config: Client__ConnectionTestHelpers.config(),
    connection: Ok(
      Some({
        lifetimeAbortController: controller,
        phase: WaitingForAuthentication({loginUrl: "https://example.test/users/log-in"}),
      }),
    ),
  }
  let session: Protocol.signInSession = {
    signal: controller.signal,
    matchesToken: token => token == "popup-token",
  }
  ({...Initialization.defaultState, connection: Some(connection)}, session)
}

let startsSignInLink = effects =>
  effects->Array.some(effect =>
    switch effect {
    | Protocol.WordPressConnectionEffect({operation: LinkAtSignIn(_)}) => true
    | _ => false
    }
  )

test("only the current organic sign-in starts a link, never a retry or stale popup", t => {
  let (state, session) = waitingForSignIn()
  let (_, otherSession) = waitingForSignIn()
  [
    (state, Protocol.ConnectionAction(RetryAuthentication)),
    (state, WordPressSignedIn(otherSession)),
    ({...state, wordPressAssistantArrival: true}, WordPressSignedIn(session)),
    ({...state, wordPressCredentialWarning: true}, WordPressSignedIn(session)),
  ]->Array.forEach(((state, action)) => {
    let (_, effects) = Reducer.next(state, action)
    t->expect(startsSignInLink(effects))->Expect.toBe(false)
  })
  let (state, effects) = Reducer.next(state, WordPressSignedIn(session))
  t->expect(startsSignInLink(effects))->Expect.toBe(true)
  t->expect(state.settingsModalTab)->Expect.toEqual(None)
  let (_, effects) = Reducer.next(state, FetchWordPressConnection)
  t->expect(effects)->Expect.toEqual([])
  let id = state.wordPressConnectionRequestId
  let failed = reduce(
    state,
    completion(id, Error(WordPressRequestFailed("Save not confirmed")), ~credentialRisk=true),
  )
  t
  ->expect(failed.wordPressSignInLink)
  ->Expect.toEqual(Client__State__Types.SignInLinkFailed("Save not confirmed"))
  t->expect(failed.wordPressCredentialWarning)->Expect.toBe(true)
  t->expect(Client__State__Selectors.wordPressSetupPromptEligible(failed))->Expect.toBe(false)
  let (_, effects) = Reducer.next(failed, ConnectionAction(RetryAuthentication))
  t->expect(startsSignInLink(effects))->Expect.toBe(false)
  let linked = reduce(state, completion(id, checked(true), ~credentialRisk=true))
  t->expect(linked.settingsModalTab)->Expect.toEqual(None)
  t->expect(Client__State__Selectors.wordPressSetupPromptEligible(linked))->Expect.toBe(true)
  let previouslyLinked = reduce(state, completion(id, checked(true)))
  t->expect(Client__State__Selectors.wordPressSetupPromptEligible(previouslyLinked))->Expect.toBe(false)
  t->expect(linked.wordPressSignInLink)->Expect.toEqual(Client__State__Types.SiteLinkedAtSignIn)
  t
  ->expect(reduce(linked, ConnectionAction(Dispose)).wordPressSignInLink)
  ->Expect.toEqual(Client__State__Types.NoSignInLink)
})

test("sign-in may issue a password only for an unlinked, enabled site", t => {
  [
    (checked(false), true),
    (checked(true), false),
    (Ok({connected: false, enabled: false}), false),
    (Ok({connected: true, enabled: false}), false),
    (Error(Protocol.WordPressRequestFailed("Check failed")), false),
    (Error(WordPressAuthRequired), false),
  ]->Array.forEach(((status, shouldLink)) =>
    t->expect(WordPressEffects.shouldLinkAtSignIn(status))->Expect.toBe(shouldLink)
  )
})

testAsync("an account switch before the queued effect cannot issue a credential", async t => {
  let (state, session) = waitingForSignIn()
  Client__EmbeddedAuth.saveToken("another-account")
  let state = ref(reduce(state, WordPressSignedIn(session)))
  await WordPressEffects.runWordPressRequest(
    action => state := reduce(state.contents, action),
    "https://example.test",
    state.contents.wordPressConnectionRequestId,
    LinkAtSignIn(session),
  )
  t
  ->expect(state.contents.wordPressSignInLink)
  ->Expect.toEqual(Client__State__Types.SignInLinkFailed("Frontman sign-in changed. Check again."))
  t->expect(state.contents.wordPressCredentialWarning)->Expect.toBe(false)
  t->expect(Client__EmbeddedAuth.loadToken())->Expect.toEqual(Some("another-account"))
})
