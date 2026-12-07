open Vitest
open FrontmanBindings
open FrontmanBindings.Bindings__Test__Playwright

@send external newContext: (browser, pageOptions) => promise<context> = "newContext"
@send external newTab: context => promise<page> = "newPage"
@send external setDefaultTimeout: (context, int) => unit = "setDefaultTimeout"
@send external routeContext: (context, string, route => promise<unit>) => promise<unit> = "route"
@send
external routeContextSocket: (context, string, webSocketRoute => unit) => promise<unit> =
  "routeWebSocket"
@send external waitForPopup: (page, @as("popup") _) => promise<page> = "waitForEvent"
@send external waitForRequest: (page, string) => promise<request> = "waitForRequest"
@send external navigationRequest: request => bool = "isNavigationRequest"
@send external requestMethod: request => string = "method"
@send external responseRequest: response => request = "request"
@send external onResponse: (page, @as("response") _, response => unit) => unit = "on"

let fixtureOrigin = env => {
  let url = WebAPI.URL.make(~url=Process.env->Dict.get(env)->Option.getOrThrow)
  switch (url.protocol, url.hostname) {
  | ("https:", "127.0.0.1" | "localhost") => url.origin
  | _ => failwith(`Expected an HTTPS loopback fixture for ${env}`)
  }
}

let directory = Process.env->Dict.get("FRONTMAN_WP_RUNTIME_DIRECTORY")
testAsync(
  "WordPress-first sign-in links once before the chooser and keeps the assistant handoff pending",
  ~skip=directory->Option.isNone,
  ~timeout=120000,
  async t => {
    let api = fixtureOrigin("FRONTMAN_WP_CLIENT_API")
    let wordpress = fixtureOrigin("FRONTMAN_WP_RUNTIME_URL")
    let spki = Process.env->Dict.get("FRONTMAN_WP_RUNTIME_SPKI")->Option.getOrThrow
    let browser = await chromium->launch({
      headless: true,
      args: [`--ignore-certificate-errors-spki-list=${spki}`],
    })
    let verify = async () => {
      let context = try {
        await browser->newContext({
          serviceWorkers: "block",
          storageState: directory->Option.getOrThrow ++ "/client.json",
        })
      } catch {
      | _ => failwith("Could not load private browser state for the handoff isolation fixture.")
      }
      context->setDefaultTimeout(30000)
      let grants = ref(0)
      let saves = ref(0)
      let connectionUrl = api ++ "/api/wordpress/connections"
      await context->routeContext("**/*", async route => {
        let req = route->request
        let url = WebAPI.URL.make(~url=req->requestUrl)
        if req->requestMethod == "POST" {
          let grant = ["/frontman/mcp/connect", "/frontman/mcp/connect-if-enabled"]->Array.some(
            suffix => url.pathname->String.endsWith(suffix),
          )
          if url.origin == wordpress && grant {
            grants := grants.contents + 1
          }
          if req->requestUrl == connectionUrl {
            saves := saves.contents + 1
          }
        }
        switch url.origin == api || url.origin == wordpress {
        | true => await route->continueRequest
        | false => await route->abort
        }
      })
      let socketOrigin = api->String.replace("https:", "wss:")
      await context->routeContextSocket("**/*", socket => {
        switch WebAPI.URL.make(~url=socket->socketUrl).origin == socketOrigin {
        | true => socket->connectToServer
        | false => socket->closeSocket
        }
      })

      let assistant = await context->newTab
      await assistant->goto(api ++ "/auth/mcp/workos?external_auth_id=local-isolation-fixture")
      let noSites = assistant->locator("#connect-no-sites")
      await noSites->waitFor
      let pending = WebAPI.URL.make(~url=assistant->pageUrl)
      t->expect(pending.origin)->Expect.toBe(api)
      t->expect(pending.pathname)->Expect.toBe("/auth/mcp/workos/pending")
      t->expect(pending.searchParams->WebAPI.URLSearchParams.has(~name="ref"))->Expect.toBe(true)
      let email = (await assistant->locator("#connect-account")->textContent)->String.trim

      let editor = await context->newTab
      let saved = ref(false)
      editor->onResponse(res => {
        let req = res->responseRequest
        if req->requestMethod == "POST" && req->requestUrl == connectionUrl {
          saved := res->responseStatus == 200
        }
      })
      let editorUrl = wordpress ++ "/index.php/frontman"
      await editor->goto(editorUrl)
      let signIn = editor->locator("a[target='frontman-embedded-auth']")
      await editor->locator("[role=dialog]:has-text('Application Password')")->waitFor
      t->expect(grants.contents)->Expect.toBe(0)
      t->expect(saves.contents)->Expect.toBe(0)
      let (popup, ()) = await Promise.all2((editor->waitForPopup, signIn->click))
      let continueAs = popup->locator("#embedded-connect-form button[type=submit]")
      await continueAs->waitFor
      t->expect((await continueAs->textContent)->String.trim)->Expect.toBe(`Continue as ${email}`)
      t->expect(await popup->locator("#assistant-requirements")->count)->Expect.toBe(0)
      await continueAs->click
      await popup->locator("h1:text-is('Authorization complete')")->waitFor

      let docs = editor->locator("a:text-is('Connect your agent')")
      await docs->waitFor
      await editor->locator("button:text-is('Edit in Frontman')")->waitFor
      t->expect(saved.contents)->Expect.toBe(true)
      t->expect(grants.contents)->Expect.toBe(1)
      t->expect(saves.contents)->Expect.toBe(1)
      t->expect(WebAPI.URL.make(~url=editor->pageUrl).origin)->Expect.toBe(wordpress)
      t
      ->expect(await editor->locator("#hosted-setup, [aria-label='WordPress assistant connection']")->count)
      ->Expect.toBe(0)

      let guide = "https://frontman.sh/docs/wordpress/connect-agent/"
      t
      ->expect(await docs->getAttribute("href"))
      ->Expect.toEqual(Null.make(guide ++ "#2-connect-your-assistant"))
      // Observe the native navigation without allowing any traffic to the docs site.
      let (visit, ()) = await Promise.all2((editor->waitForRequest(guide ++ "**"), docs->click))
      t->expect(visit->navigationRequest)->Expect.toBe(true)

      let openGeneral = async () => {
        await editor->goto(editorUrl)
        await editor
        ->locator("fieldset.contents:not([disabled])")
        ->waitFor(~options={state: "attached"})
        await editor->locator("[aria-label='Settings']")->click
        await editor->locator("button:has-text('General')")->click
      }
      await openGeneral()
      await editor->locator("button:text-is('Disable MCP')")->click
      let optedOut = editor->locator("button:text-is('Enable MCP')")
      await optedOut->waitFor
      await openGeneral()
      await optedOut->waitFor
      t->expect(grants.contents)->Expect.toBe(1)
      t->expect(saves.contents)->Expect.toBe(1)

      t->expect(assistant->pageUrl == pending.href)->Expect.toBe(true)
      await assistant->reload
      await assistant->locator("#connect-selected-site")->waitFor
      await assistant->locator("#connect-continue")->waitFor
      t->expect(assistant->pageUrl == pending.href)->Expect.toBe(true)
    }
    await verify()->Bindings__Test__Promise.finallyAsync(() => browser->close)
  },
)
