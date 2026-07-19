# Third-Party Notices

Pomegranate optionally supports locally running Neural TTS and a local LaMa
image-inpainting helper. The following software and model weights are not
bundled with the Pomegranate source code or application. They are installed or
downloaded separately into the user's local environment when the optional setup
is performed.

## Qwen3-TTS

- Original model: `Qwen/Qwen3-TTS-12Hz-0.6B-CustomVoice`
- MLX conversion used by Pomegranate:
  `mlx-community/Qwen3-TTS-12Hz-0.6B-CustomVoice-8bit`
- License: Apache License 2.0
- Original model:
  <https://huggingface.co/Qwen/Qwen3-TTS-12Hz-0.6B-CustomVoice>
- MLX conversion:
  <https://huggingface.co/mlx-community/Qwen3-TTS-12Hz-0.6B-CustomVoice-8bit>

Qwen3-TTS is provided by its respective authors and contributors. Pomegranate
is not affiliated with or endorsed by the Qwen team.

## mlx-audio

- Project: `Blaizzy/mlx-audio`
- License: MIT License
- Source: <https://github.com/Blaizzy/mlx-audio>

## Irodori-TTS

- Original model: `Aratako/Irodori-TTS-600M-v3-VoiceDesign`
- MLX conversion used by Pomegranate:
  `mlx-community/Irodori-TTS-600M-v3-VoiceDesign-8bit`
- License: MIT License
- Original model:
  <https://huggingface.co/Aratako/Irodori-TTS-600M-v3-VoiceDesign>
- MLX conversion:
  <https://huggingface.co/mlx-community/Irodori-TTS-600M-v3-VoiceDesign-8bit>

## LaMa

- Project: `advimman/lama`
- License: Apache License 2.0
- Source: <https://github.com/advimman/lama>

## simple-lama-inpainting

- Project: `enesmsahin/simple-lama-inpainting`
- License: Apache License 2.0
- Source: <https://github.com/enesmsahin/simple-lama-inpainting>

Pomegranate's optional setup installs this wrapper into `.pomegranate-lama/`.
Neither the Python package nor the LaMa weights are bundled with the app or this
repository.

## Distribution note

If a future Pomegranate distribution bundles any of these packages or model
weights, that distribution must also include the applicable license text,
copyright notices, and any other notices required by the corresponding
upstream project.
