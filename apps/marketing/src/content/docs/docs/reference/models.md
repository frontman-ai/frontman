---
title: Models & Providers
description: Compare Frontman's supported AI providers, current model IDs, authentication methods, account restrictions, and model selection behavior.
---

Frontman offers a curated catalog of models for text, coding, and tool use. A catalog entry does not guarantee access through your account. Provider plans, workspace rules, and rollouts can restrict access.

The [provider configuration](https://github.com/frontman-ai/frontman/blob/main/apps/frontman_server/config/providers.exs) defines the picker options. See [API Keys & Providers](/docs/api-keys/) for connection instructions.

## OpenAI

**Connection:** ChatGPT OAuth through Codex, not an OpenAI API key.

| Model | ID |
|-------|----|
| GPT-6.2 Sol | `gpt-6.2-sol` |
| GPT-6.3 Astra | `gpt-6.3-astra` |
| GPT-6.1 Terra | `gpt-6.1-terra` |
| GPT-6.1 Sol | `gpt-6.1-sol` |
| GPT-6 Astra | `gpt-6-astra` |
| GPT-6 Sol | `gpt-6-sol` |
| GPT-6 Luna | `gpt-6-luna` |

See [OpenAI's Codex model guidance](https://developers.openai.com/codex/models) for account access.

## Anthropic

**Connection:** Anthropic API key or OAuth with an eligible Claude subscription. Account access still applies to each model.

| Model | ID |
|-------|----|
| Claude Sonnet 5.6 | `claude-sonnet-5-6` |
| Claude Opus 5.6 | `claude-opus-5-6` |
| Claude Fable 5.2 | `claude-fable-5-2` |
| Claude Sonnet 5.5 | `claude-sonnet-5-5` |
| Claude Opus 5.5 | `claude-opus-5-5` |
| Claude Fable 5.1 | `claude-fable-5-1` |
| Claude Haiku 5.5 | `claude-haiku-5-5` |
| Claude Opus 5 | `claude-opus-5` |
| Claude Sonnet 5 | `claude-sonnet-5` |
| Claude Fable 5 | `claude-fable-5` |
| Claude Opus 4.8 | `claude-opus-4-8` |
| Claude Opus 4.7 | `claude-opus-4-7` |
| Claude Opus 4.6 | `claude-opus-4-6` |
| Claude Sonnet 4.6 | `claude-sonnet-4-6` |
| Claude Haiku 4.5 | `claude-haiku-4-5-20251001` |

See [Anthropic's model reference](https://platform.claude.com/docs/en/about-claude/models/overview) and [Claude Code model configuration](https://code.claude.com/docs/en/model-config) for capabilities and subscription restrictions.

## OpenRouter

**Connection:** OpenRouter API key. IDs belong to OpenRouter, not to the upstream provider's direct connection.

| Model | ID |
|-------|----|
| GPT-6.2 Sol | `openai/gpt-6.2-sol` |
| GPT-6.3 Astra | `openai/gpt-6.3-astra` |
| GPT-6.2 Sol Pro | `openai/gpt-6.2-sol-pro` |
| GPT-6.2 Astra Pro | `openai/gpt-6.2-astra-pro` |
| GPT-6.1 Terra | `openai/gpt-6.1-terra` |
| GPT-6.1 Terra Pro | `openai/gpt-6.1-terra-pro` |
| GPT-6.1 Sol | `openai/gpt-6.1-sol` |
| GPT-6.1 Sol Pro | `openai/gpt-6.1-sol-pro` |
| GPT-6 Astra | `openai/gpt-6-astra` |
| GPT-6 Astra Pro | `openai/gpt-6-astra-pro` |
| GPT-6 Sol | `openai/gpt-6-sol` |
| GPT-6 Sol Pro | `openai/gpt-6-sol-pro` |
| GPT-6 Luna | `openai/gpt-6-luna` |
| GPT-6 Luna Pro | `openai/gpt-6-luna-pro` |
| GPT-5.6 Terra | `openai/gpt-5.6-terra` |
| GPT-5.6 Sol | `openai/gpt-5.6-sol` |
| GPT-5.6 Luna | `openai/gpt-5.6-luna` |
| GPT-5.5 | `openai/gpt-5.5` |
| GPT-5.5 Pro | `openai/gpt-5.5-pro` |
| Claude Sonnet 5.6 | `anthropic/claude-sonnet-5.6` |
| Claude Opus 5.6 | `anthropic/claude-opus-5.6` |
| Claude Fable 5.2 | `anthropic/claude-fable-5.2` |
| Claude Opus 5.5 | `anthropic/claude-opus-5.5` |
| Claude Sonnet 5.5 | `anthropic/claude-sonnet-5.5` |
| Claude Fable 5.1 | `anthropic/claude-fable-5.1` |
| Claude Haiku 5.5 | `anthropic/claude-haiku-5.5` |
| Claude Opus 5 | `anthropic/claude-opus-5` |
| Claude Sonnet 5 | `anthropic/claude-sonnet-5` |
| Claude Opus 4.8 | `anthropic/claude-opus-4.8` |
| Claude Sonnet 4.6 | `anthropic/claude-sonnet-4.6` |
| Claude Haiku 4.5 | `anthropic/claude-haiku-4.5` |
| Claude Sonnet Latest | `~anthropic/claude-sonnet-latest` |
| Claude Haiku Latest | `~anthropic/claude-haiku-latest` |
| Gemini 4 Carbon | `google/gemini-4-carbon` |
| Gemini 4 Neon | `google/gemini-4-neon` |
| Gemini 4 Hydrogen | `google/gemini-4-hydrogen` |
| Gemini Helium | `google/gemini-helium` |
| Gemini 4 Argon | `google/gemini-4-argon` |
| Gemini 3.8 Flash | `google/gemini-3.8-flash` |
| Gemini 3.1 Pro Preview | `google/gemini-3.1-pro-preview` |
| Gemini Flash Latest | `~google/gemini-flash-latest` |
| Gemini Pro Latest | `~google/gemini-pro-latest` |
| Kimi K3.1 Pro | `moonshotai/kimi-k3.1-pro` |
| Kimi K3.2 Flash | `moonshotai/kimi-k3.2-flash` |
| Kimi K3 | `moonshotai/kimi-k3` |
| Kimi Latest | `~moonshotai/kimi-latest` |
| DeepSeek V4.1 Flash 1214 | `deepseek/deepseek-v4.1-flash-1214` |
| DeepSeek V4.1 Flash 1017 | `deepseek/deepseek-v4.1-flash-1017` |
| DeepSeek V4.1 Flash | `deepseek/deepseek-v4.1-flash` |
| MiniMax M4 | `minimax/minimax-m4` |
| MiniMax M3.1 Flash | `minimax/minimax-m3.1-flash` |
| MiniMax M3 | `minimax/minimax-m3` |
| GLM 5.4 | `z-ai/glm-5.4` |
| GLM 5.3 (free) | `z-ai/glm-5.3:free` |
| GLM 5.3 Prime | `z-ai/glm-5.3-prime` |
| GLM 5.3 | `z-ai/glm-5.3` |
| GLM 5.3 FlashX | `z-ai/glm-5.3-flashx` |
| GLM 5.3 Flash | `z-ai/glm-5.3-flash` |
| Qwen4 Max | `qwen/qwen4-max` |
| Qwen4 35B A3B | `qwen/qwen4-35b-a3b` |
| Qwen3.8 Max Prime | `qwen/qwen3.8-max-prime` |
| Intellect 4 (free) | `prime-intellect/intellect-4:free` |
| Grok 4.7 | `x-ai/grok-4.7` |

The free GLM 5.3 and Intellect 4 routes support text only. The listed MiniMax routes are paid. The free MiniMax M3.1 Flash route is retired.

Keep the leading `~` in latest-model aliases. OpenRouter can change the model behind an alias. The [live OpenRouter catalog](https://openrouter.ai/api/v1/models) lists current IDs and supported parameters.

## Fireworks AI

**Connection:** Fireworks API key. Router IDs and model IDs are distinct API identifiers.

| Model | ID |
|-------|----|
| Kimi K3.1 Pro | `accounts/fireworks/models/kimi-k3p1-pro` |
| Kimi K3 Fast | `accounts/fireworks/routers/kimi-k3-fast` |
| Kimi K3 | `accounts/fireworks/models/kimi-k3` |
| DeepSeek V4.1 Flash 1214 | `accounts/fireworks/models/deepseek-v4p1-flash-1214` |
| DeepSeek V4.1 Flash 1017 | `accounts/fireworks/models/deepseek-v4p1-flash-1017` |
| DeepSeek V4.1 Flash | `accounts/fireworks/models/deepseek-v4p1-flash` |
| MiniMax M4 | `accounts/fireworks/models/minimax-m4` |
| MiniMax M3.1 Flash | `accounts/fireworks/models/minimax-m3p1-flash` |
| MiniMax M3 | `accounts/fireworks/models/minimax-m3` |
| GLM 5.4 | `accounts/fireworks/models/glm-5p4` |
| GLM 5.3 Fast | `accounts/fireworks/routers/glm-5p3-fast` |
| GLM 5.3 | `accounts/fireworks/models/glm-5p3` |
| GLM 5.3 Flash | `accounts/fireworks/models/glm-5p3-flash` |
| Qwen4 Max | `accounts/fireworks/models/qwen4-max` |
| Qwen3.8 Max | `accounts/fireworks/models/qwen3p8-max` |
| Ember 1 | `accounts/fireworks/models/ember-1` |

## NVIDIA

**Connection:** NVIDIA API key for the NVIDIA-hosted endpoint.

| Model | ID |
|-------|----|
| Kimi K3.1 Pro | `moonshotai/kimi-k3.1-pro` |
| Qwen4 35B A3B | `qwen/qwen4-35b-a3b` |
| Nemotron 3.5 Super VL 120B A12B | `nvidia/nemotron-3.5-super-vl-120b-a12b` |
| Nemotron 3.5 Lightning 30B A3B | `nvidia/nemotron-3.5-lightning-30b-a3b` |
| GLM 5.3 Flash | `z-ai/glm-5.3-flash` |

## Selection and availability

Frontman keeps your saved model while it remains available. Otherwise, it selects the first available option. Connecting a provider selects the first model in its table. Retrying a failed turn keeps its original model.

Retired Frontman choices include GPT-5.6 and GPT-5.3 Codex Spark on Codex, Claude Opus 4.5 on Anthropic, and Kimi K3, DeepSeek V4.1 Flash, and GLM 5.3 on NVIDIA.

Google and xAI have no direct picker entries. Their listed models are available through OpenRouter.
