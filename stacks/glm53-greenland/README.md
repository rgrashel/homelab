# glm53-greenland (greenland)

GLM-5.3-Flash (local-inference-lab QAD checkpoint, LIL vLLM image karmic-kraken-beta-20261020, preset glm53-tp2) on greenland's
2 RTX PRO 6000 Workstation cards. Rick 2026-12-22 chose it to try instead of DeepSeek there. Weights: stack model-dl job
glm53-flash-qad-96f27f8 (branch head e901b7d4 = the preset's pin 96f27f8c by the image's content digest).

    ./apply.sh glm53-greenland greenland        # checks the download, builds the HF cache (hardlinks), never starts anything
    ~/.homelab/stacks/glm53-greenland/start.sh  # on greenland, after ~/.homelab/stacks/ds41-greenland/stop.sh
    ~/.homelab/stacks/glm53-greenland/stop.sh

API on 127.0.0.1:8000 only (model GLM-5.3-Flash); no LiteLLM route, no boot unit (ds41-greenland-boot still starts DeepSeek
at boot). Back to DeepSeek: stop.sh here, then ds41-greenland/start.sh.
