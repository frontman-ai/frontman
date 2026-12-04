open Vitest

module Connection = Client__ConnectionReducer
module Reducer = Client__State__StateReducer

let config: Connection.config = {
  acp: Connection.ACP.makeConfig(
    ~endpoint="ws://localhost",
    ~loginUrl="http://localhost/users/log-in",
    ~getAuthToken=() => None,
    ~name="test",
    ~version="1",
    ~_meta=JSON.Encode.object(Dict.fromArray([("framework", JSON.Encode.string("wordpress"))])),
  ),
  relay: Connection.Relay.makeConfig(~baseUrl="http://localhost"),
  mcp: Connection.MCPServer.makeConfig(),
}

let signal = (state: Client__State__Types.state) => {
  let connection = state.connection->Option.getOrThrow
  let runtime = connection.connection->Result.getOrThrow->Option.getOrThrow
  runtime.lifetimeAbortController.signal
}

test("WordPress authentication retries retain the connection lifetime", t => {
  let (state, _) = Reducer.next(
    Client__State__Initialization.defaultState,
    InitializeConnection(config),
  )
  let currentSignal = signal(state)
  let (state, _) = Reducer.next(
    state,
    ConnectionAction(
      ConnectionResultReceived({
        signal: currentSignal,
        result: Error(AuthenticationRequired({loginUrl: "http://localhost/users/log-in"})),
      }),
    ),
  )
  let (state, _) = Reducer.next(state, ConnectionAction(RetryAuthentication))
  t->expect(signal(state) === currentSignal)->Expect.toBe(true)
})
