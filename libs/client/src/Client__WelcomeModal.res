module Dialog = Client__UI__Dialog
module Button = Client__UI__Button

@react.component
let make = (~loginUrl: string, ~linkWordPressSite=false, ~onSignIn: string => unit) => {
  let assistantArrival = Client__RuntimeConfig.read().assistantSetupRequested
  let (waiting, setWaiting) = React.useState(() => false)
  let (error, setError) = React.useState(() => None)
  let authorizationRef = React.useRef(None)

  React.useEffect0(() => {
    Some(
      () =>
        authorizationRef.current->Option.forEach((
          authorization: Client__EmbeddedAuthPopup.authorization,
        ) => authorization.cancel()),
    )
  })

  let handleSignIn = event => {
    ReactEvent.Mouse.preventDefault(event)
    authorizationRef.current->Option.forEach((
      authorization: Client__EmbeddedAuthPopup.authorization,
    ) => authorization.cancel())
    setWaiting(_ => true)
    setError(_ => None)
    authorizationRef.current = Some(
      Client__EmbeddedAuthPopup.start(
        ~loginUrl,
        ~onSuccess=token => {
          authorizationRef.current = None
          onSignIn(token)
        },
        ~onError=reason => {
          authorizationRef.current = None
          setWaiting(_ => false)
          setError(_ => Some(
            switch reason {
            | PopupBlocked => "Allow popups for this site and try signing in again."
            | PopupClosed => "The sign-in window closed before you finished."
            | AuthorizationTimedOut => "Sign-in timed out. Open the sign-in window again."
            },
          ))
        },
      ),
    )
  }

  <Dialog open_={true} onOpenChange={(_, _) => ()}>
    <Dialog.Content className="text-center" showCloseButton={false}>
      <Dialog.Header>
        <div className="mx-auto">
          <Client__FrontmanLogo size=48 />
        </div>
        <Dialog.Title> {React.string("Welcome to Frontman")} </Dialog.Title>
        <Dialog.Description>
          {React.string(
            assistantArrival
              ? "Sign in to connect your WordPress site to your AI assistant."
              : linkWordPressSite
              ? `You’re 10 seconds away from editing your WordPress site with AI.`
              : "Sign in to edit your website with AI.",
          )}
        </Dialog.Description>
      </Dialog.Header>
      <div className="space-y-4">
        {error->Option.mapOr(React.null, message => <p role="alert"> {React.string(message)} </p>)}
        {waiting
          ? <p role="status" className="text-xs text-muted-foreground">
              {React.string("Continue in the sign-in window.")}
            </p>
          : React.null}
        <a
          href={loginUrl}
          target="frontman-embedded-auth"
          className={Button.buttonVariants(~variant=Button.Variant.Secondary)}
          onClick=handleSignIn
        >
          {React.string(
            switch waiting {
            | true => "Open sign-in again"
            | false => "Sign in"
            },
          )}
        </a>
        {linkWordPressSite
          ? <details className="text-xs text-muted-foreground">
              <summary className="cursor-pointer">{React.string("What access does Frontman get?")}</summary>
              <p className="mt-2 text-left">
                {React.string(`If MCP is on and this site is new to your Frontman account, signing in creates a WordPress Application Password. It lets Frontman read, change, and delete content with your administrator permissions. To revoke access, remove “Frontman MCP” under Application Passwords in your WordPress profile. Turning off MCP does not revoke the password.`)}
              </p>
            </details>
          : React.null}
      </div>
    </Dialog.Content>
  </Dialog>
}
