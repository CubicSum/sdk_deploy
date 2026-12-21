# S10 control core

The part of the [S10 SDK](../S10_sdk_deploy) that does not need the `drdds`
messages: the state machine, the keyboard, gamepad and UDP input interfaces,
the safe controller and the policy inference. The sources stay in
`src/S10_sdk_deploy`; this package only builds them.

It exists as its own package so that `colcon build --packages-up-to
s10_sdk_deploy` compiles it at the same time as `drdds` instead of after it.
`s10_sdk_deploy` then only adds the DDS interfaces, the state machine entry
point and `main.cpp`, and links both.
