# llama-scripts

Shell scripts for running local LLMs with [llama.cpp](https://github.com/ggml-org/llama.cpp)
(`llama-server`). Tested on AMD RX 9070 XT (16 GiB VRAM) with 32 GiB RAM.

| Script | Model | Notes |
|---|---|---|
| `muse-glimmer-30b.sh` | Muse-Glimmer-1.5-30B (dense, Ora-3.1bpw + Q8_0 vision) | `--fit`, mmap, q8 KV, reasoning effort `xhigh` |
| `qwen4_35b_a3b_q4_k_xl.sh` | Qwen4-35B-A3B (MoE, UD-Q4_K_XL + BF16 vision) | 128K single slot, `--n-cpu-moe 27`, CPU vision, two-token MTP |

Both scripts share helpers in `common.sh` (keep it next to the scripts) and
preserve their tuned defaults — every setting is overridable via environment
variables; run `<script> --help` for the full list.

```sh
./muse-glimmer-30b.sh --check          # validate paths/values, print command, don't start
CTX=65536 ./qwen4_35b_a3b_q4_k_xl.sh  # lower the context budget
HOST=0.0.0.0 API_KEY=secret ./muse-glimmer-30b.sh   # LAN access, authenticated
```

Qwen4 prioritizes text generation on the 16 GiB RX 9070 XT. Running the vision
projector on the CPU leaves room for three more layers of experts on the GPU.
Images still work, but take longer to process. Set `MMPROJ_GPU=1` to restore
GPU vision and the previous 30 CPU expert layers, or `MMPROJ=0` for text only.
If other applications need more VRAM, raise `N_CPU_MOE` before reducing `CTX`.

Validation fails before starting: missing binary/model/mmproj, non-integer
`CTX`/`PORT`, out-of-range ports, and invalid KV types / reasoning levels are
rejected. By default the server binds `127.0.0.1` (loopback only); binding
`0.0.0.0` without `API_KEY` prints a warning.

## Pi Coding Agent

Update `~/.pi/agent/models.json` before starting a script:

```json
{
  "$schema": "https://pi.dev/schemas/models.schema.json",
  "providers": {
    "local-llama": {
      "baseUrl": "http://127.0.0.1:8081/v1",
      "api": "openai-completions",
      "apiKey": "none",
      "models": [
        {
          "id": "Qwen4-35B-A3B-UD-Q4_K_XL",
          "name": "Qwen4-35B-A3B-UD-Q4_K_XL",
          "contextWindow": 131072,
          "maxTokens": 32768,
          "reasoning": true,
          "input": ["text", "image"]
        },
        {
          "id": "Muse-Glimmer-1.5-30B-Ora-3.1bpw",
          "name": "Muse-Glimmer-1.5-30B-Ora-3.1bpw",
          "contextWindow": 131072,
          "maxTokens": 32768,
          "reasoning": true,
          "input": ["text", "image"]
        }
      ]
    }
  }
}
```

## Tests

```sh
shellcheck common.sh muse-glimmer-30b.sh qwen4_35b_a3b_q4_k_xl.sh tests/test_scripts.sh
./tests/test_scripts.sh   # stub llama-server; no GPU or real models needed
```
