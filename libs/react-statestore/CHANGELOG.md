# @frontman-ai/react-statestore

## 2.0.0

### Major Changes

- [#2168](https://github.com/frontman-ai/frontman/pull/2168) [`4204ab2`](https://github.com/frontman-ai/frontman/commit/4204ab2c23ed203fc6d9d55ce681fd6d55c85748) Thanks [@BlueHotDog](https://github.com/BlueHotDog)! - Require an explicit `~handleEffect` argument when creating a store or using the reducer hook. The reducer interface no longer requires a handler member.

  Move selected model persistence and task load failure logging from client reducers into their effect handlers.

  Pass task, message, attachment, annotation, and error identities and timestamps into reducer transitions explicitly.

## 1.0.3

### Patch Changes

- [#1905](https://github.com/frontman-ai/frontman/pull/1905) [`c101951`](https://github.com/frontman-ai/frontman/commit/c101951b95cbb762f103da2f9b9210d5ec7a6449) Thanks [@dependabot](https://github.com/apps/dependabot)! - Update the jsdom test dependency from 30.0.1 to 30.1.0.

- [#1910](https://github.com/frontman-ai/frontman/pull/1910) [`58c1989`](https://github.com/frontman-ai/frontman/commit/58c19896ec1714a4a5c9dd772df0aa62dbd5f905) Thanks [@dependabot](https://github.com/apps/dependabot)! - Update use-sync-external-store to 1.7.0.

## 1.0.2

### Patch Changes

- [#1515](https://github.com/frontman-ai/frontman/pull/1515) [`9d6c858`](https://github.com/frontman-ai/frontman/commit/9d6c858d6aebc96a4d62b8358619292aa9bfa591) Thanks [@dependabot](https://github.com/apps/dependabot)! - Raise the minimum React peer version to 19.2.8 alongside React DOM.

## 1.0.1

### Patch Changes

- [#1230](https://github.com/frontman-ai/frontman/pull/1230) [`6d04707`](https://github.com/frontman-ai/frontman/commit/6d047076a003b8a6de359cd6f3dabcce4523b808) Thanks [@dependabot](https://github.com/apps/dependabot)! - Align React peer dependencies with React DOM 19.2.7.

- [#1235](https://github.com/frontman-ai/frontman/pull/1235) [`5a5a284`](https://github.com/frontman-ai/frontman/commit/5a5a284ce87b839a12824eec8f8d05ef0ff0e54a) Thanks [@BlueHotDog](https://github.com/BlueHotDog)! - Fix dependency metadata so Yarn installs without peer warnings.

## 1.0.0

### Major Changes

- [#1117](https://github.com/frontman-ai/frontman/pull/1117) [`bd25abe`](https://github.com/frontman-ai/frontman/commit/bd25abeae89df34517dfd2c87cbe9818f58f4c9d) Thanks [@BlueHotDog](https://github.com/BlueHotDog)! - Rename the ChatGPT OAuth surface to OpenAI and simplify provider auth resolution.

  Breaking change: client state, actions, selectors, and OAuth endpoints now use OpenAI names instead of ChatGPT names. Existing selected-model localStorage values with the `openai:` prefix are migrated to `openai_codex:` automatically.

## 0.2.2

### Patch Changes

- [#1012](https://github.com/frontman-ai/frontman/pull/1012) [`9b645f8`](https://github.com/frontman-ai/frontman/commit/9b645f85e286e9a65e7ca0de3a43767ddb7aab51) Thanks [@dependabot](https://github.com/apps/dependabot)! - Align React and ReactDOM dependency ranges for the ReactDOM update.

## 0.2.1

### Patch Changes

- [#625](https://github.com/frontman-ai/frontman/pull/625) [`632b54e`](https://github.com/frontman-ai/frontman/commit/632b54e8a100cbc29ac940a23e7f872780e1ebfd) Thanks [@BlueHotDog](https://github.com/BlueHotDog)! - Minor improvements: tree navigation for annotation markers, stderr log capture fix, and publish guard for npm packages
  - Add parent/child tree navigation controls to annotation markers in the web preview
  - Fix log capture to intercept process.stderr in addition to process.stdout (captures Astro [ERROR] messages)
  - Add duplicate-publish guard to `make publish` in nextjs, vite, and react-statestore packages

## 0.2.0

### Minor Changes

- [#511](https://github.com/frontman-ai/frontman/pull/511) [`3ba5208`](https://github.com/frontman-ai/frontman/commit/3ba5208f0ef332653a199a7b78e210c5a6ee0190) Thanks [@BlueHotDog](https://github.com/BlueHotDog)! - Open-source `@frontman-ai/react-statestore` as an independent npm package. Remove internal logging dependency, disable ReScript namespace for cleaner module imports, rename package from `@frontman/react-statestore` to `@frontman-ai/react-statestore`, and migrate all consumer references in `libs/client/`.

## 0.1.0

### Initial Release

- **StateReducer**: Local component state with pure reducers and managed side effects
- **StateStore**: Global state store with concurrent-safe selectors via `useSyncExternalStoreWithSelector`
- Efficient custom equality comparison for selectors
- First-class ReScript support with module functor interface
