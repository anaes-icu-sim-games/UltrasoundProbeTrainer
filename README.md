# Ultrasound Probe Trainer

**Version 0.14.0 (December 2026).**

A free game for practising how to move an ultrasound probe to find a needle tip and keep it in view as the needle advances, as in ultrasound-guided regional anaesthesia. It is for people who are new to this, and it runs in a web browser on a computer or a phone.

**Play it:** https://anaes-icu-sim-games.github.io/UltrasoundProbeTrainer/

- On a computer, use the keyboard. The keys are listed under the image, and the Controls button switches to arrows you can click.
- On a phone, hold it upright, and press and hold the arrows round the probe. Hide the instructions once you have read them; More brings them back.
- The first visit downloads about 10 MB.

## What is in it

1. Understanding the ultrasound image
2. Optimising the settings of the machine: depth, gain, frequency and midline
3. Understanding probe movements: slide, fan / rock, rotate, heel-toe and pressure
4. Advancing the needle
5. Keep the needle in view
6. Find the tip
7. Out of plane
8. Final game: five hidden needles, scored on finding them with little probe movement

There is also a free sandbox. Nothing is timed. The nerve, artery and veins are simplified and are not a guide to anatomy.

## Privacy and feedback

The game asks two optional questions at the start and has an optional feedback form. It also keeps an anonymous log of which parts are used and how they went, including final game scores. You can switch the log off on the first screen.

- Records carry a random code made on your device. The game never asks for your name or login, and the name typed for the top ten stays in your own browser.
- Records go to a Cloudflare database set up for this game. The receiver does not read or store IP addresses, but GitHub and Cloudflare see them while passing requests on, as any web host does.
- Please do not type anything that could identify a person into the feedback boxes.

`cloudflare/` holds the receiver and how to set it up. The questions are in `data/feedback.json`.

## Limits

The ultrasound image is drawn by the computer. It is not a recording, and it has not been validated as a teaching or assessment tool. Scores are for fun and are not a measure of competence.

## Running and changing it

Open the folder in Godot 4.7. Lesson wording and settings are in `data/`, the code is in `scripts/`, and the ultrasound image is drawn by `shaders/bmode.gdshader`. The web version is in `docs/`: to rebuild it, use Project > Export > Web. `tools/` holds automatic checks.

Adding `?lesson=4.1` to the web address opens a lesson directly.

## Disclaimer

For education only. It does not replace supervised training, local policies or guidance. You should not undertake any procedure you are not competent or appropriately supervised to perform.

Created by Matthew Palethorpe. Licensed CC BY-NC 4.0, see LICENSE.
