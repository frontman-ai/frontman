%%raw("import './index.css'")

FrontmanLogs.Logs.setLogLevel(
  if Client__Env.isDev {
    Debug
  } else {
    Error
  },
)
FrontmanLogs.Logs.addHandler(FrontmanLogs.Logs.Console.handler)
FrontmanLogs.Logs.addHandler(FrontmanAiFrontmanClient.FrontmanClient__Sentry__LogHandler.handler)

Client__Heap.init()

@val external importMetaUrl: string = "import.meta.url"
external asReactElement: WebAPI.DomTypes.element => Dom.element = "%identity"

type clientConfig = {
  clientName: string,
  endpoint: string,
  loginUrl: string,
  apiBaseUrl: string,
}

let getConfig = (): clientConfig => {
  let url = WebAPI.URL.make(~url=importMetaUrl)
  let params = url.searchParams
  let get = name =>
    if params->WebAPI.URLSearchParams.has(~name) {
      params->WebAPI.URLSearchParams.get(name)->Null.toOption
    } else {
      None
    }
  let host = switch get("host") {
  | Some(h) => h
  | None => JsError.throwWithMessage("host param is required")
  }
  {
    clientName: get("clientName")->Option.getOr("unknown"),
    endpoint: `wss://${host}/socket`,
    loginUrl: `https://${host}/users/log-in`,
    apiBaseUrl: `https://${host}`,
  }
}

let mount = (rootElement, config) => {
  let root = ReactDOM.Client.createRoot(rootElement->asReactElement)
  Client__State.Actions.fetchUserProfile(~apiBaseUrl=config.apiBaseUrl)
  root->ReactDOM.Client.Root.render(
    <React.StrictMode>
      <Client__FrontmanProvider.Provider
        clientName={config.clientName} endpoint={config.endpoint} loginUrl={config.loginUrl}
      >
        <Client__App />
      </Client__FrontmanProvider.Provider>
    </React.StrictMode>,
  )
}

let document = WebAPI.DomGlobal.document
document->WebAPI.Document.addEventListener(Custom("DOMContentLoaded"), _ => {
  document
  ->WebAPI.Document.querySelector("#root")
  ->Null.toOption
  ->Option.forEach(rootElement => {
    let config = getConfig()
    let legacyWarningButton =
      config.clientName == "wordpress"
        ? document
          ->WebAPI.Document.querySelector(
            "#frontman-warning-overlay:not([hidden]) button#frontman-warning-dismiss",
          )
          ->Null.toOption
        : None
    switch legacyWarningButton {
    | None => mount(rootElement, config)
    | Some(button) =>
      button->WebAPI.Element.addEventListener(
        Custom("click"),
        _ => mount(rootElement, config),
        ~options={once: true},
      )
      button
      ->FrontmanBindings.Bindings__WebAPI.unsafeHtmlElementFromElement
      ->WebAPI.HTMLElement.focus
    }
  })
})
