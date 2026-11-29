# Local coding models behind llama.cpp's OpenAI-compatible API at
# http://127.0.0.1:8080/v1 (pi, Aider, Continue, OpenCode, ...).
#
# Router mode: the server lists every model in the preset below and starts
# the one a request names (pi's /model), unloading the other first. Each
# model's GGUF downloads to /var/cache/llama-cpp the first time it's asked for.
#
# Made for 8 GB of VRAM and 64 GB of RAM. Both are MoEs with 3B active
# parameters, so `fit` keeps attention and the KV cache on the GPU and puts
# as many experts there as fit; the rest run on the CPU from RAM.
#
# After 30 idle minutes a model sleeps and gives the VRAM back for games;
# the next request loads it again.
{ lib, pkgs, ... }:

let
  presets = lib.generators.toINIWithGlobalSection { } {
    globalSection.version = 1;
    sections = {
      # Shared by every model; a model's own section overrides these.
      "*" = {
        # One slot. With the default (auto = 4) the slots share one KV cache,
        # so two conversations at once (78K + 53K) overflow it mid-request.
        # With one slot a second request waits its turn instead.
        parallel = 1;
        ctx-size = 131072;
        flash-attn = "on";
        cache-type-k = "q8_0";
        cache-type-v = "q8_0";
        fit = "on";              # picks how many layers' experts go to RAM
        fit-target = 768;        # MiB left free for the desktop

        # Experts read from RAM: loaded, not mmap-ed, so the page cache can't
        # drop them under memory pressure (llama.cpp warns about mmap here).
        load-mode = "none";

        threads = 22;            # physical cores; SMT siblings slow decoding down
        sleep-idle-seconds = 1800;
      };

      # ~22 GB. Qwen recommends >= 128K so thinking has room. Only 10 of its
      # 40 layers keep a KV cache, so this still fits on the card at q8_0.
      # Sampling: Qwen's thinking-mode settings for precise coding.
      "qwen3.6-35b-a3b" = {
        hf-repo = "unsloth/Qwen3.6-35B-A3B-GGUF:UD-Q4_K_XL";
        temp = 0.6;
        top-p = 0.95;
        top-k = 20;
        min-p = 0.0;
      };

      # The same model with refusals abliterated (huihui-ai), ~21 GB. imatrix
      # Q4_K_M from mradermacher; same settings as the stock one.
      "qwen3.6-35b-a3b-abliterated" = {
        hf-repo = "mradermacher/Huihui-Qwen3.6-35B-A3B-abliterated-i1-GGUF:Q4_K_M";
        temp = 0.6;
        top-p = 0.95;
        top-k = 20;
        min-p = 0.0;
      };

      # 80B, non-thinking coder. ~38 GB: the 4-bit that leaves RAM for the
      # desktop (Q4_K_XL is ~50 GB). Sampling: Qwen's recommendation.
      "qwen3-coder-next" = {
        hf-repo = "unsloth/Qwen3-Coder-Next-GGUF:UD-IQ4_XS";
        temp = 1.0;
        top-p = 0.95;
        top-k = 40;
        min-p = 0.01;
      };
    };
  };
in
{
  services.llama-cpp = {
    enable = true;
    package = pkgs.llama-cpp-vulkan;   # RADV; ROCm on gfx1200 isn't worth the trouble
    settings = {
      # Arguments here override the preset, so per-model settings live there.
      models-preset = pkgs.writeText "llama-models.ini" presets;
      models-max = 1;          # both don't fit in RAM at once
    };
  };

  # Mesa's shader cache under the service's cache dir instead of the
  # read-only home, so pipelines aren't recompiled on every load.
  systemd.services.llama-cpp.environment.XDG_CACHE_HOME = "/var/cache/llama-cpp";
}
