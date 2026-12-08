open Vitest

test("uses the raw configured host and preserves an existing client name", t => {
  let host = "API.FRONTMAN.SH:443"
  let config = FrontmanAstro__Config.makeFromObject({
    host,
    clientUrl: "https://cdn.example/client.js?clientName=custom",
  })
  t->expect(config.host)->Expect.toBe(host)
  t->expect(config.isDev)->Expect.toBe(true)
  t
  ->expect(config.clientUrl)
  ->Expect.toBe("https://cdn.example/client.js?clientName=custom&host=API.FRONTMAN.SH%3A443")
})
