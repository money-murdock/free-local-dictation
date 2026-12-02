# Third-party components

This repository publishes the application's own source code. It does not vendor the following runtime binaries or model weights. The setup script obtains them separately from their respective distributors.

| Component | Purpose | Upstream |
| --- | --- | --- |
| whisper.cpp | Local speech recognition runtime | [Source and MIT license](https://github.com/ggml-org/whisper.cpp) |
| OpenAI Whisper small.en | English speech-recognition model, distributed in GGML format | [Whisper source and MIT license](https://github.com/openai/whisper), [GGML model distributor](https://huggingface.co/ggerganov/whisper.cpp) |
| Ollama | Local model runtime | [Source and MIT license](https://github.com/ollama/ollama) |
| Qwen2.5-7B-Instruct | Local text cleanup model, used through Ollama's qwen2.5:7b tag | [Model and Apache 2.0 license](https://huggingface.co/Qwen/Qwen2.5-7B-Instruct) |
| Homebrew | Installation of whisper.cpp and its dependencies | [Homebrew](https://brew.sh) |

Third-party components retain their own copyright notices and license obligations. The application's MIT license does not replace those licenses.

Wispr Flow is referenced only to describe the general dictation workflow that inspired this independent project. No Wispr Flow source, branding, assets, account access or service is included.
