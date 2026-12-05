# Native EXLA references

`tactical_exla/` contains the v3 schema, Float32 weights, and CPU EXLA fixtures
exported from Tactical checkpoint
`fa1c8587ea9c702b27106f4297f045c4eacf07eba648505ab3bab04afced3d3e`.
The fixtures cover individual frames, a padded mixed-character batch, and one
Adam step. Both Mix and Node tests check the export. Set `SPIRE_TACTICAL_BUNDLE`
to exercise a fresh bundle from `mix spire.export`.

`strategic_exla/` contains the width-12 reference for six decisions across the
three printed Acts, including compact experience, PPO gradients, Adam, and GAE.
