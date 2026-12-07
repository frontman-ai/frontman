type state = Client__State__Types.state

let useSelector = selection => StateStore.useSelector(Client__State__Store.store, selection)

module Selectors = Client__State__Selectors
module UserContentPart = Client__State__Types.UserContentPart
module AssistantContentPart = Client__State__Types.AssistantContentPart

module Actions = {
  let wordPressAuthenticationRequired = loginUrl =>
    Client__State__Store.dispatch(WordPressAuthenticationRequired(loginUrl))

  let reloadAfterWordPressLogin = () => Client__State__Store.dispatch(ReloadAfterWordPressLogin)

  let connectWordPress = () => Client__State__Store.dispatch(ConnectWordPress)

  let wordPressSignedIn = (~signal, ~token) =>
    Client__State__Store.dispatch(WordPressSignedIn({signal, matchesToken: current => current === token}))

  let fetchWordPressConnection = () => Client__State__Store.dispatch(FetchWordPressConnection)

  let setWordPressAccess = enabled => Client__State__Store.dispatch(SetWordPressAccess(enabled))

  let addUserMessage = (~content, ~annotationId=?) =>
    Promise.make((resolve, _) =>
      Client__State__Store.dispatch(
        AddUserMessage({
          id: Client__Message.UserMessageId.make(),
          timestamp: Date.now(),
          content,
          annotationId,
          onComplete: resolve,
        }),
      )
    )

  let setCurrentPreviewUrl = (~url) =>
    Client__State__Store.dispatch(
      TaskAction({target: CurrentTask, action: NavigatePreview({url: url})}),
    )

  let observePreviewUrl = (~clientId: string, ~navigationKey: int, ~url: string) =>
    Client__State__Store.dispatch(
      PreviewAction({clientId, navigationKey, action: PreviewUrlObserved({url: url})}),
    )

  let setPreviewFrame = (
    ~clientId,
    ~navigationKey,
    ~context: option<Client__PreviewFrame.context>,
  ) => {
    let (contentDocument, contentWindow) = switch context {
    | Some({doc, win}) => (Some(doc), Some({FrontmanBindings.Bindings__WebAPI.window: win}))
    | None => (None, None)
    }
    Client__State__Store.dispatch(
      PreviewAction({
        clientId,
        navigationKey,
        action: SetPreviewFrame({contentDocument, contentWindow}),
      }),
    )
  }

  let setDeviceMode = (~deviceMode) =>
    Client__State__Store.dispatch(
      TaskAction({target: CurrentTask, action: SetDeviceMode({deviceMode: deviceMode})}),
    )

  let setOrientation = (~orientation) =>
    Client__State__Store.dispatch(
      TaskAction({target: CurrentTask, action: SetOrientation({orientation: orientation})}),
    )

  let toggleDeviceMode = () =>
    Client__State__Store.dispatch(TaskAction({target: CurrentTask, action: ToggleDeviceMode}))

  let toggleWebPreviewSelection = () =>
    Client__State__Store.dispatch(TaskAction({target: CurrentTask, action: ToggleAnnotationMode}))

  let toggleAnnotation = (~element, ~tagName) =>
    Client__State__Store.dispatch(
      TaskAction({
        target: CurrentTask,
        action: ToggleAnnotation({
          id: WebAPI.Window.current->WebAPI.Window.crypto->WebAPI.Crypto.randomUUID,
          element,
          tagName,
        }),
      }),
    )

  let addAnnotation = (~element, ~tagName) =>
    Client__State__Store.dispatch(
      TaskAction({
        target: CurrentTask,
        action: AddAnnotation({
          id: WebAPI.Window.current->WebAPI.Window.crypto->WebAPI.Crypto.randomUUID,
          element,
          tagName,
        }),
      }),
    )

  let addAnnotations = (~elements: array<Client__Task__Reducer.annotationElement>) =>
    Client__State__Store.dispatch(
      TaskAction({
        target: CurrentTask,
        action: AddAnnotations({
          elements: elements->Array.map(el => {
            Client__Task__Reducer.id: WebAPI.Window.current
            ->WebAPI.Window.crypto
            ->WebAPI.Crypto.randomUUID,
            element: el.element,
            tagName: el.tagName,
          }),
        }),
      }),
    )

  let removeAnnotation = (~id) =>
    Client__State__Store.dispatch(
      TaskAction({target: CurrentTask, action: RemoveAnnotation({id: id})}),
    )

  let clearAnnotations = () =>
    Client__State__Store.dispatch(TaskAction({target: CurrentTask, action: ClearAnnotations}))

  let updateAnnotationComment = (~id, ~comment) =>
    Client__State__Store.dispatch(
      TaskAction({target: CurrentTask, action: UpdateAnnotationComment({id, comment})}),
    )

  let highlightAnnotation = (~annotationId, ~selector) =>
    Client__State__Store.dispatch(HighlightAnnotation({annotationId, selector}))

  let closeAnnotationPopup = () =>
    Client__State__Store.dispatch(
      TaskAction({target: CurrentTask, action: SetActivePopupAnnotationId({id: None})}),
    )

  let switchTask = (~taskId) => Client__State__Store.dispatch(SwitchTask({taskId: taskId}))

  let deleteTask = (~taskId) =>
    Client__State__Store.dispatch(
      DeleteTask({
        taskId,
        replacementClientId: WebAPI.Window.current->WebAPI.Window.crypto->WebAPI.Crypto.randomUUID,
      }),
    )

  let clearCurrentTask = () =>
    Client__State__Store.dispatch(
      ClearCurrentTask({
        replacementClientId: WebAPI.Window.current->WebAPI.Window.crypto->WebAPI.Crypto.randomUUID,
      }),
    )

  let cancelTurn = () => Client__State__Store.dispatch(CancelTurn)

  let executePendingPlan = () => {
    let id = Client__Message.UserMessageId.make()
    Client__State__Store.dispatch(ExecutePendingPlan({id, timestamp: Date.now()}))
  }

  let connection = action => Client__State__Store.dispatch(ConnectionAction(action))

  let fetchUserProfile = (~apiBaseUrl: string) =>
    Client__State__Store.dispatch(FetchUserProfile({apiBaseUrl: apiBaseUrl}))

  let unqueueMessage = (~taskId: string, ~messageId: string) =>
    Client__State__Store.dispatch(
      TaskAction({target: ForTask(taskId), action: UnqueueMessage({messageId: messageId})}),
    )

  let retryTurn = (~taskId: string, ~retriedErrorId: string) =>
    Client__State__Store.dispatch(
      TaskAction({target: ForTask(taskId), action: RetryTurn({retriedErrorId: retriedErrorId})}),
    )

  let setSettingsModalTab = (tab: option<Client__State__Types.settingsTab>) =>
    Client__State__Store.dispatch(SetSettingsModalTab({tab: tab}))
  let openSettingsModal = () => setSettingsModalTab(Some(Client__State__Types.General))
  let openSettingsModalOnProviders = () => setSettingsModalTab(Some(Client__State__Types.Providers))
  let openSettingsModalOnBilling = () => setSettingsModalTab(Some(Client__State__Types.Billing))
  let startWordPressAssistantArrival = () => Client__State__Store.dispatch(StartWordPressAssistantArrival)
  let openFrontmanEditor = () =>
    Client__State__Store.dispatch(OpenFrontmanEditor((WebAPI.Window.current->WebAPI.Window.location).href))
  let dismissBillingCheckout = () => Client__State__Store.dispatch(BillingCheckoutDismissed)
  let requestBilling = request => Client__State__Store.dispatch(RequestBilling(request))
  let closeSettingsModal = () => setSettingsModalTab(None)

  let fetchApiKeySettings = () => Client__State__Store.dispatch(FetchApiKeySettings)

  let saveOpenRouterKey = (~key) =>
    Client__State__Store.dispatch(SaveApiKey({provider: OpenRouter, key}))

  let resetOpenRouterKeySaveStatus = () =>
    Client__State__Store.dispatch(ResetApiKeySaveStatus({provider: OpenRouter}))

  let saveAnthropicKey = (~key) =>
    Client__State__Store.dispatch(SaveApiKey({provider: Anthropic, key}))

  let resetAnthropicKeySaveStatus = () =>
    Client__State__Store.dispatch(ResetApiKeySaveStatus({provider: Anthropic}))

  let saveFireworksKey = (~key) =>
    Client__State__Store.dispatch(SaveApiKey({provider: Fireworks, key}))

  let resetFireworksKeySaveStatus = () =>
    Client__State__Store.dispatch(ResetApiKeySaveStatus({provider: Fireworks}))

  let saveNvidiaKey = (~key) => Client__State__Store.dispatch(SaveApiKey({provider: Nvidia, key}))

  let resetNvidiaKeySaveStatus = () =>
    Client__State__Store.dispatch(ResetApiKeySaveStatus({provider: Nvidia}))

  let setSelectedModelValue = (~value) =>
    Client__State__Store.dispatch(SetSelectedModelValue({value: value}))

  let setSelectedAgentId = (~agentId: string) =>
    Client__State__Store.dispatch(SetSelectedAgentId(agentId))

  let fetchAnthropicOAuthStatus = () => Client__State__Store.dispatch(FetchAnthropicOAuthStatus)

  let initiateAnthropicOAuth = () => Client__State__Store.dispatch(InitiateAnthropicOAuth)

  let exchangeAnthropicOAuthCode = (~code, ~verifier) =>
    Client__State__Store.dispatch(ExchangeAnthropicOAuthCode({code, verifier}))

  let disconnectAnthropicOAuth = () => Client__State__Store.dispatch(DisconnectAnthropicOAuth)

  let resetAnthropicOAuthError = () => Client__State__Store.dispatch(ResetAnthropicOAuthError)

  let cancelAnthropicOAuth = () => Client__State__Store.dispatch(CancelAnthropicOAuth)

  let fetchOpenAIOAuthStatus = () => Client__State__Store.dispatch(FetchOpenAIOAuthStatus)

  let initiateOpenAIOAuth = () => Client__State__Store.dispatch(InitiateOpenAIOAuth)

  let disconnectOpenAIOAuth = () => Client__State__Store.dispatch(DisconnectOpenAIOAuth)

  let resetOpenAIOAuthError = () => Client__State__Store.dispatch(ResetOpenAIOAuthError)

  let checkForUpdate = (~apiBaseUrl, ~installedVersion, ~target) =>
    Client__State__Store.dispatch(CheckForUpdate({apiBaseUrl, installedVersion, target}))

  let dismissUpdateBanner = () => Client__State__Store.dispatch(DismissUpdateBanner)

  let fetchCustomProviders = () => Client__State__Store.dispatch(FetchCustomProviders)

  let saveCustomProvider = (~draft: Client__State__Types.customProviderDraft) =>
    Client__State__Store.dispatch(SaveCustomProvider(draft))

  let deleteCustomProvider = (~id, ~lockVersion) =>
    Client__State__Store.dispatch(DeleteCustomProvider(id, lockVersion))

  let acknowledgeCustomProviderMutation = () =>
    Client__State__Store.dispatch(AcknowledgeCustomProviderMutation)

  let questionReceived = (~taskId, ~questions, ~toolCallId, ~resolveOk, ~resolveError) => {
    let dispatch = action =>
      Client__State__Store.dispatch(TaskAction({target: ForTask(taskId), action}))
    dispatch(QuestionReceived({questions, toolCallId, resolveOk, resolveError}))
    () => dispatch(QuestionDetached({resolveOk: resolveOk}))
  }

  let questionStepChanged = (~taskId, ~step) =>
    Client__State__Store.dispatch(
      TaskAction({target: ForTask(taskId), action: QuestionStepChanged({step: step})}),
    )

  let questionOptionToggled = (~taskId, ~questionIndex, ~label) =>
    Client__State__Store.dispatch(
      TaskAction({target: ForTask(taskId), action: QuestionOptionToggled({questionIndex, label})}),
    )

  let questionCustomTextChanged = (~taskId, ~questionIndex, ~text) =>
    Client__State__Store.dispatch(
      TaskAction({
        target: ForTask(taskId),
        action: QuestionCustomTextChanged({questionIndex, text}),
      }),
    )

  let questionPerQuestionSkipped = (~taskId, ~questionIndex) =>
    Client__State__Store.dispatch(
      TaskAction({
        target: ForTask(taskId),
        action: QuestionPerQuestionSkipped({questionIndex: questionIndex}),
      }),
    )

  let questionSubmitted = (~taskId) =>
    Client__State__Store.dispatch(TaskAction({target: ForTask(taskId), action: QuestionSubmitted}))

  let questionAllSkipped = (~taskId) =>
    Client__State__Store.dispatch(TaskAction({target: ForTask(taskId), action: QuestionAllSkipped}))

  let questionCancelled = (~taskId) =>
    Client__State__Store.dispatch(TaskAction({target: ForTask(taskId), action: QuestionCancelled}))
}
