open Vitest

module Config = FrontmanNextjs__Config

test("normalizes the production host before selecting client assets", t => {
  let config = Config.makeFromObject({host: " HTTPS://API.FRONTMAN.SH:443/path "})
  t->expect(config.host)->Expect.toBe("api.frontman.sh")
  t->expect(config.isDev)->Expect.toBe(false)
  let url = WebAPI.URL.make(~url=config.clientUrl)
  t
  ->expect(url.searchParams->WebAPI.URLSearchParams.get("host")->Null.toOption)
  ->Expect.toEqual(Some("api.frontman.sh"))
})

test("requires a host on explicit client URLs and leaves them unchanged", t => {
  let clientUrl = "https://cdn.example/client.js?host=override"
  let config = Config.makeFromObject({clientUrl: clientUrl})
  t->expect(config.clientUrl)->Expect.toBe(clientUrl)
  t
  ->expect(() => Config.makeFromObject({clientUrl: "https://cdn.example/client.js"}))
  ->Expect.toThrow
})
