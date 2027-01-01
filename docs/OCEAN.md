# Ocean: FFT experiment and what the game uses

Tested [2Retr0/GodotOceanWaves](https://github.com/2Retr0/GodotOceanWaves) (MIT, commit a171446) in Godot 4.8 at 1600x900, vsync off.
`experiments/ocean_bench` is a stripped copy with a benchmark script.

## It does not run on 4.8 unmodified

Written for 4.3. Two fixes were needed in the copy; without them the sea is flat and the log fills with errors:

- push constants must be exactly the shader's block size (it padded to 16 bytes);
- `spectrum_modulate.glsl` declared its image `readonly`, which no longer matches the shared uniform set.

## Results (average frame time, whole frame)

| Setting | RTX 4070 Laptop, Forward+ | Intel UHD, Mobile renderer |
|---|---|---|
| no water | 0.2 ms | 2.7 ms |
| 1024 px, 3 cascades, 50 Hz, spray + fog (as shipped) | 1.1 ms | 47 ms |
| 1024 px, 50 Hz | 0.9 ms | 46 ms |
| 512 px, 50 Hz | 0.6 ms | driver crash / hang |
| 256 px, 50 Hz | 0.5 ms | driver crash |
| 256 px, low mesh, 30 Hz | 0.5 ms | driver crash |
| 128 px, low mesh, 30 Hz | 0.4 ms | driver crash |
| 1024 px, simulation frozen | - | 5 ms |

- On the integrated GPU nearly all of the cost is the FFT compute, not drawing the water.
- Every size below 1024 lost the Vulkan device there, and 512 on Direct3D 12 hung the driver. The cause was not found, so there are no low-end numbers for small sizes.
- No phone was tested. The Intel GPU is only a stand-in for weak hardware.
- It needs `RenderingDevice` compute. The web export uses the Compatibility renderer, which has none, so it cannot run in a browser.
- Wave heights live on the GPU; floating ships on them needs a readback.

## Decision

The game uses its own shader (`game/client/shaders/ocean.gdshader`). Browser support was dropped later; phones are still a target, and the FFT
compute is what weak GPUs cannot afford, so the decision stands.

- **Swell:** five Gerstner waves (`waves.gdshaderinc`), also summed on the CPU (`ocean.gd`) so ships ride them.
- **Chop:** `waves.png`, one FFT ocean patch baked offline by `game/tools/bake_textures.py`, sampled at three sizes and angles.
- **Foam, reefs, caustics, cloud shadows:** channels of one more baked texture, `sea.png`.
- **Hull foam and wakes** follow the same surface heights. `hull_foam.gdshader` approximates the stock hull from its length and beam. The raised bow crest fades just past the shoulders. `ship_view.gd` records six seconds of bow and stern positions, and `wake.gdshader` spreads the two trails independently along the direction each row had at emission. These local effects leave buoyancy unchanged.
- **Whirlpools** damp the swell and lower the ocean surface. The spiral samples foam at fixed world coordinates. The nearest 16 whirlpools share their positions and opening times with the ocean, buoyancy, wakes and guides. Keep the profile in `Ocean.height()` and `waves.gdshaderinc` in sync.
- **Rain** uses wind-aligned streaks. Nearby water shows small impacts that alter the reflected light. The impact positions are procedural and independent of individual falling particles.
- **Mesh:** four square rings, each twice as coarse as the last (2-16 m cells, 3-24 m on phones), moved by whole coarse cells so vertices never slide over the waves.
- No compute, no depth or screen reads.

Whole game, same view, 1600x900, after the visual pass:

| GPU | Renderer and settings | Average frame |
|---|---|---|
| RTX 4070 Laptop | Forward+, desktop | 2.0 ms |
| RTX 4070 Laptop | Mobile, phone settings | 1.4 ms |
| Intel UHD | Mobile, phone settings | 8.5 ms |

No real phone has been tested. `-- low` on the command line forces the phone settings on a PC.
