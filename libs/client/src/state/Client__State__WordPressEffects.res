open Client__State__Protocol

module Types = Client__State__Types
module Log = FrontmanLogs.Logs.Make({
  let component = #StateReducer
})
let requireEmbeddedAuthentication = Client__State__RequestAuth.requireEmbeddedAuthentication

// A read is never consent. Only the popup-bound operation may follow a
// definitive unlinked + enabled status with a credential request.
let shouldLinkAtSignIn = (status: result<wordPressConnection, wordPressError>) =>
  switch status {
  | Ok({connected: false, enabled: true}) => true
  | Ok(_) | Error(_) => false
  }

let completeWordPressRequest = (dispatch, token, requestId, result, ~credentialRisk) => {
  let result = switch (Client__EmbeddedAuth.loadToken() == token, result) {
  | (false, _) => Error(WordPressRequestFailed("Frontman sign-in changed. Check again."))
  | (true, Error(WordPressAuthRequired)) =>
    requireEmbeddedAuthentication(dispatch)
    result
  | (true, _) => result
  }
  dispatch(WordPressConnectionCompletion({requestId, result, credentialRisk}))
}

let runWordPressRequest = async (dispatch, apiBaseUrl, requestId, operation) => {
  let token = Client__EmbeddedAuth.loadToken()
  let session = switch operation {
  | LinkAtSignIn(session) => Some(session)
  | _ => None
  }
  let current = () =>
    token == Client__EmbeddedAuth.loadToken() &&
      session->Option.mapOr(true, session =>
        !session.signal.aborted && token->Option.mapOr(false, session.matchesToken)
      )
  let signal = () => {
    let timeout = WebAPI.AbortSignal.timeout(30000)
    session->Option.mapOr(timeout, session => WebAPI.AbortSignal.any([session.signal, timeout]))
  }
  let changed = Error(WordPressRequestFailed("Frontman sign-in changed. Check again."))
  let credentialRisk = ref(false)
  let result = try {
    switch (current(), token->Option.filter(token => token->String.trim != "")) {
    | (false, _) => changed
    | (true, None) => Error(WordPressAuthRequired)
    | (true, Some(bearer)) =>
      let headers = WebAPI.HeadersInit.fromDict(
        Dict.fromArray([
          ("Authorization", Client__EmbeddedAuth.authorizationHeaderValue(bearer)),
          ("Content-Type", "application/json"),
        ]),
      )
      let account = async (path, body, schema) => {
        switch current() {
        | false => changed
        | true =>
          let response = await WebAPI.Fetch.fetch(
            `${apiBaseUrl}/api/wordpress/connections${path}`,
            ~init={
              method: body->Option.isSome ? "POST" : "GET",
              headers,
              ?body,
              redirect: WebAPI.FetchTypes.Error,
              cache: WebAPI.FetchTypes.NoStore,
              signal: Null.make(signal()),
            },
          )
          switch (response.status, response.ok) {
          | (401, _) => Error(WordPressAuthRequired)
          | (_, false) =>
            Error(WordPressRequestFailed("Could not check or save the connection. Try again."))
          | (_, true) =>
            let json = await response->WebAPI.Response.json
            Ok(json->S.decodeOrThrow(~from=S.json, ~to=schema))
          }
        }
      }
      let runtime = Client__RuntimeConfig.read()
      let relay = Client__WordPressRelay.makeConfig(
        ~baseUrl=Client__RelayBaseUrl.current(),
        ~nonce=runtime.wpNonce,
        ~isCurrent=current,
        ~onAuthenticationRequired=() =>
          dispatch(WordPressAuthenticationRequired(runtime.wordpressLoginUrl)),
      )
      let request = async step => {
        let path = switch step {
        | #check => "status"
        | #approve => session->Option.isSome ? "connect-if-enabled" : "connect"
        | #access(enabled) => enabled ? "enable" : "disable"
        }
        credentialRisk := step == #approve
        let response = await relay.fetch(
          `${relay.baseUrl}/frontman/mcp/${path}`,
          {
            method: step == #check ? "GET" : "POST",
            signal: Null.make(signal()),
          },
        )
        switch (response.ok, step) {
        | (false, _) =>
          let json = await response->WebAPI.Response.json
          let error = json->S.decodeOrThrow(~from=S.json, ~to=Types.wordPressConnectionErrorSchema)
          credentialRisk := credentialRisk.contents && Types.wordPressCredentialRisk(error)
          Error(WordPressRequestFailed(error.error))
        | (true, #access(_)) =>
          let json = await response->WebAPI.Response.json
          let saved = json->S.decodeOrThrow(~from=S.json, ~to=Types.wordPressAccessStatusSchema)
          Ok({connected: true, enabled: saved.enabled})
        | (true, #check) =>
          let json = await response->WebAPI.Response.json
          let local = json->S.decodeOrThrow(~from=S.json, ~to=Types.wordPressLocalStatusSchema)
          let query = WebAPI.URLSearchParams.make()
          query->WebAPI.URLSearchParams.set(~name="catalog_url", ~value=local.catalog_url)
          let saved = await account(
            `/status?${query->WebAPI.URLSearchParams.toString}`,
            None,
            Types.wordPressSavedStatusSchema,
          )
          saved->Result.map(saved => {connected: saved.connected, enabled: local.enabled})
        | (true, #approve) =>
          let body = await response->WebAPI.Response.text
          let saved = await account(
            "",
            Some(WebAPI.BodyInit.fromString(body)),
            Types.wordPressConnectionResponseSchema,
          )
          saved->Result.map(_ => {connected: true, enabled: true})
        }
      }
      switch operation {
      | CheckConnection => await request(#check)
      | ApproveConnection => await request(#approve)
      | UpdateAccess(enabled) => await request(#access(enabled))
      | LinkAtSignIn(_) =>
        let status = await request(#check)
        switch (current(), shouldLinkAtSignIn(status)) {
        | (false, _) => changed
        | (true, true) => await request(#approve)
        | (true, false) => status
        }
      }
    }
  } catch {
  | exn =>
    Log.error(~error=JsExn.fromException(exn), "WordPress connection request failed")
    Error(WordPressRequestFailed("Could not confirm WordPress access. Check again."))
  }
  completeWordPressRequest(
    dispatch,
    token,
    requestId,
    current() ? result : changed,
    ~credentialRisk=credentialRisk.contents,
  )
}
