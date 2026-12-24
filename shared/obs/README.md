<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# The OBS setup

Records you in the bottom right corner of a 1080p picture. The room is visible only as a blurred area
around you. That area follows you when you move, and the dust in it swirls when you speak. Outside it, faint
bars show the polarised sky a desert ant steers by.

## Install

1. Install [OBS Studio](https://obsproject.com) and the plugin
   [obs-backgroundremoval](https://github.com/royshil/obs-backgroundremoval/releases) 2.1.0 or later.
   The webcam must deliver 1920x1080 as MJPEG.
2. Close OBS. It overwrites its settings when it exits.
3. Run the installer on Windows:

   ```powershell
   pwsh -File shared/obs/Install-ObsSetup.ps1 -Microphone 'part of its name'
   ```

4. Start OBS. Choose `Kataglyphis` under *Profile* and under *Scene Collection*.

The installer adds its own profile and scene collection, and leaves yours alone. `-Camera` picks one of
several webcams. Without `-Microphone` OBS uses the Windows default. Pass `-Encoder x264` on a machine
without an NVIDIA card. `-Force` replaces an installed copy and keeps the old one as a backup.

## Files

| File | Holds |
| --- | --- |
| `Install-ObsSetup.ps1` | Finds the devices and fills the two templates |
| `scenes.json` | The scenes, the picture filters and the microphone filters |
| `basic.ini` | The profile: 1080p, 30 fps, high recording quality |
| `silhouette.lua` | The filter that follows you |

## Adjust it

- **Area, dust and sky:** *Webcam silhouette* > *Filters* > *Silhouette*. Each effect has a slider, and 0
  turns it off.
- **Blur:** *Webcam* > *Filters* > *Blur background*.
- **Voice:** speak 5 to 10 cm from the microphone. Loud speech should peak near -10 dB. If not, change
  *Gain*, which is 15 dB for a quiet dynamic microphone.
- **Your screen behind you:** add a display capture to *Main*, below *Webcam silhouette*.

## How the silhouette works

The scene *Webcam silhouette* holds the webcam, whose own filter blurs the room. A second background
filter on that scene cuts the person out. `silhouette.lua` blurs the cut-out's alpha into a soft shape,
smooths it over time and shows the webcam only inside it. The optional line is one contour of the same shape.

- *Line* is off. Set it to 0.45 for a fine mint line. The bright spot on it is the sun. It crosses from left to right between 6 and 18 o'clock by the
  computer's clock. In the other twelve hours it is the moon.
- The bars use the formula of [`sky-compass.js`](../web/javascript/sky-compass.js), so they turn with the sun.
- The line glows where the shape changes. It dims after two silent seconds and comes back when you speak.
- The space around you drifts slowly, in waves of 12 to 20 seconds. Line and ant move with it.
- The dust swirls and glows with your voice: the filter reads the level of the source *Microphone*.
- A few specks of dust float through that space. They keep a margin around the cut-out, which misses fine hair.
- The room fades to a greyed mint, and you get softer highlights, a little warmth and a fine grain.
- A small desert ant walks along the edge over your shoulders and rests at the sun. The next one comes 90 seconds later.
- Keep the source name *Webcam*, or change it in the filter too.
- Until the shape is ready the filter draws nothing, so the room never shows.
- The line's colours are the mint and the sun of [`brand.css`](../web/css/brand.css), copied by hand.

`windows/scripts/tests/Obs.Setup.Tests.ps1` tests the installer. No test covers the shader: after a
change to it, record a few seconds in OBS and look.
