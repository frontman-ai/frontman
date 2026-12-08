@@live
let apiHost = "api.frontman.sh"

@@live
let devApiHost = "frontman.local:4000"

/** The production client bundle URL. */
let clientJs = "https://app.frontman.sh/frontman.es.js"

/** The production client CSS URL. */
let clientCss = "https://app.frontman.sh/frontman.css"

/** The local dev client entry point (used when developing frontman itself). */
let devClientJs = "http://localhost:5173/src/Main.res.mjs"

let normalizeConfiguredHost = host => {
  let trimmed = host->String.trim
  let candidate = switch trimmed->String.includes("://") {
  | true => trimmed
  | false => "https://" ++ trimmed
  }

  try {
    let parsed = WebAPI.URL.make(~url=candidate)
    let normalized = switch parsed.port {
    | "" | "443" => parsed.hostname
    | port => `${parsed.hostname}:${port}`
    }
    normalized->String.toLowerCase
  } catch {
  | _ => trimmed->String.toLowerCase
  }
}

let defaultClientUrl = (~isDev) =>
  FrontmanBindings.Process.env
  ->Dict.get("FRONTMAN_CLIENT_URL")
  ->Option.getOr(isDev ? devClientJs : clientJs)

let defaultClientCssUrl = (~isDev) => isDev ? None : Some(clientCss)

let clientUrlWithDefaults = (~baseUrl, ~clientName, ~host) => {
  let url = WebAPI.URL.make(~url=baseUrl)
  let setIfMissing = (~name, ~value) =>
    switch url.searchParams->WebAPI.URLSearchParams.has(~name) {
    | true => ()
    | false => url.searchParams->WebAPI.URLSearchParams.set(~name, ~value)
    }
  setIfMissing(~name="clientName", ~value=clientName)
  setIfMissing(~name="host", ~value=host)
  url.href
}
