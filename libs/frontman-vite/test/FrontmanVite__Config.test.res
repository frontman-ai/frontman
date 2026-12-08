open Vitest

test("keeps a non-default port and fills only missing client URL parameters", t => {
  let config = FrontmanVite__Config.makeFromObject({
    host: " Example.COM:444/path ",
    clientUrl: "https://cdn.example/client.js?host=",
  })
  t->expect(config.host)->Expect.toBe("example.com:444")
  t->expect(config.clientUrl)->Expect.toBe("https://cdn.example/client.js?host=&clientName=vite")
})
