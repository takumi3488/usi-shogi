# Sound sources

## piece.caf

- Source: `Audio/impactWood_light_002.ogg` from "Impact Sounds" 1.0 by Kenney (https://kenney.nl/assets/impact-sounds)
- License: Creative Commons Zero (CC0 1.0), http://creativecommons.org/publicdomain/zero/1.0/
- Changes: leading silence removed and converted to 16-bit PCM CAF:
  ```sh
  ffmpeg -i impactWood_light_002.ogg -af "silenceremove=start_periods=1:start_threshold=-50dB" -c:a pcm_s16le piece.wav
  afconvert -f caff -d LEI16 piece.wav piece.caf
  ```
