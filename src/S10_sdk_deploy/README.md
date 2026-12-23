# S10 SDK Deploy

[![Discord](https://img.shields.io/badge/-Discord-5865F2?style=flat&logo=Discord&logoColor=white)](https://discord.gg/gdM9mQutC8)

## 1. Overview

This repository provides the ROS 2 and MuJoCo simulation environment for the S10 quadruped-wheeled robot.

The default MuJoCo scene is `S10.xml`, which includes the unscaled S10 robot model.

```mermaid
graph LR
    A["/rl_deploy"] -->|/JOINTS_CMD| B["/mujoco_simulation"]
    B -->|/IMU_DATA| A
    B -->|/JOINTS_DATA| A
```

## 2. Setup

### 2.1. Prerequisites

Use Ubuntu 22.04 with ROS 2 Humble.

### 2.2. Clone the Repository and Install Dependencies

```bash
pip install "numpy < 2.0" mujoco scipy
```

### 2.3. Build for Sim-to-Sim

Source ROS and build with the `x86` platform flag:

```bash
source /opt/ros/humble/setup.bash
colcon build --packages-up-to s10_sdk_deploy --cmake-args -DBUILD_PLATFORM=x86
```

For sim-to-real deployment, use the `arm` build described in Section 4.

## 3. Sim-to-Sim

The simulation workflow requires two terminals with the same `ROS_DOMAIN_ID`.

### 3.1. Start the Deployment Node

In Terminal 1, run:

```bash
export ROS_DOMAIN_ID=1
source install/setup.bash
ros2 run s10_sdk_deploy rl_deploy
```

### 3.2. Start the MuJoCo Simulator

In Terminal 2, run:

```bash
export ROS_DOMAIN_ID=1
source install/setup.bash
python3 src/S10_sdk_deploy/interface/robot/simulation/mujoco_simulation_ros2.py
```

### 3.3. Keyboard Control

Press the following keys in the terminal running `rl_deploy`:

| Key | Action |
| --- | --- |
| `z` | Stand up (default position) |
| `c` | Enter RL control mode |
| `x` | Lie down |
| `w/a/s/d` | Forward / left / backward / right |
| `q/e` | Rotate counterclockwise / clockwise |

Right-click the simulator window and select "always on top" if it loses focus during testing.

## 4. Sim-to-Real

The deployment code can run directly on the S10. Unlike sim-to-sim, real-robot deployment uses the ARM build target, requires SDK mode to be enabled from the gamepad, and does not require the MuJoCo simulation process.

**Please first use the OTA upgrade function in the handle settings to upgrade the hardware to at least version 2.5.6. We require an SDK authentication code to activate SDK mode. Please contact our technical support team to get this unique code for each robot.**

### 4.1. Enable SDK Mode

Contact technical support to obtain the authorization code before enabling SDK mode. Then enable SDK mode on the robot using the gamepad.

### 4.2. Transfer and Build

```bash
# Computer and gamepad should both connect to WiFi
# WiFi: S10 ********
# Password: 12345678 (If wrong, contact technical support)

# scp to transfer files to S10 (open a terminal on your local computer)
ssh user@10.21.33.103 'mkdir -p ~/S10_sdk_deploy/src'
scp -r ~/sdk_deploy/src/drdds ~/sdk_deploy/src/S10_sdk_deploy user@10.21.33.103:~/S10_sdk_deploy/src

# ssh connect for remote development
ssh user@10.21.33.103
cd S10_sdk_deploy
source /opt/ros/foxy/setup.bash
colcon build --packages-up-to s10_sdk_deploy --cmake-args -DBUILD_PLATFORM=arm
```

### 4.3. Start the Deployment Node

From the workspace root, run:

```bash
source install/setup.bash
ros2 run s10_sdk_deploy rl_deploy
```

### 4.4. Real-Robot Gamepad Controls

The real-robot deployment supports gamepad control. The input method is chosen where the state machine is constructed, in [`src/s10_deploy.cpp`](src/s10_deploy.cpp) (`RemoteCommandType::kGamepad` for the gamepad, `kKeyBoard` for the keyboard; `main.cpp` only calls it). To switch the input method, edit the state-machine construction lines in that file, then rebuild the workspace.

| Input | Action |
| --- | --- |
| Button `C` | Enter the stand-up state. |
| Button `A` | Enter the RL control state after the robot is standing. |
| Button `B` | Enter the lie-down state. |
| Button `D` | Enter the joint-damping state. |
| Left joystick | Send forward and lateral velocity commands. |
| Right joystick | Send rotational velocity commands. |

### 4.5 Tuning the Policy PD Gains

The `kp` and `kd` applied to the RL policy are set in
[`run_policy/s10_policy_gains.cpp`](run_policy/s10_policy_gains.cpp): one line per gain, `(hipx, hipy, knee, wheel)` for a leg, shared by the four legs. Edit the values and rebuild as in Section 4.2. Only that file is compiled again before `rl_deploy` is relinked, and the gains in effect are printed when the policy starts.

### 4.6 How the Build Is Organised

The build command and the sources are the same as before; what changed is how the sources are grouped and scheduled. The C++ code of the SDK is compiled into two static libraries. `s10_control_core` (the state machine, the inputs and the policy) is built by the package `s10_control_core`, together with the `interface` library of the SDK's `interface` directory; that package does not depend on `drdds`, so colcon builds the two packages at the same time: these files compile while `drdds` is still being configured and its code generated. `s10_dds_interfaces` (the rclcpp endpoints and the DDS interface) is built by `drdds` (`src/drdds/cmake/s10_dds_interfaces.cmake`) together with the code it generates from the message definitions, as soon as the generated headers exist. `s10_sdk_deploy` itself only compiles `main.cpp` and links `rl_deploy`. Headers only declare, so the files can be compiled in parallel; the small files are compiled in batches. The files with an rclcpp endpoint are compiled two per translation unit: a translation unit costs about 5.5 s of fixed time whatever it holds (parsing rclcpp and Eigen, and instantiating and optimising the parts of rclcpp that do not depend on the message type) and about 3 s per endpoint, so this makes the three shortest units, which fit on the four big cores of the S10. There is no precompiled header: each unit parses what it needs itself, in parallel, as soon as make runs; a precompiled header of rclcpp takes 13 s to build and made the build 6 s longer on the bench. The files which use the DDS interfaces do not parse the node, publisher and subscription headers of rclcpp at all: the interfaces hold their endpoints through the two base classes of rclcpp ([`interface/robot/hardware/dds_endpoints.hpp`](interface/robot/hardware/dds_endpoints.hpp)), and publishing a command and spinning the node are defined with the endpoints, where rclcpp is parsed anyway. Most of the time of these units is GCC optimising at -O3 the code it instantiates from rclcpp, which does not depend on how the build is organised. While `drdds` is configured, the generators of rosidl run in two stages in one process tree each: the type description and the C++ headers are generated first, while CMake configures, so that the build starts with the headers there and the DDS interface layer compiles at once; every other generator runs by its build rule at the same time as that layer compiles (the interface files are parsed once per stage), and the lookups every generator module repeats are made once: the Python interpreter and the IDL files of the packages the interfaces depend on (`src/drdds/cmake/lookups_once.cmake`); the small libraries generated from the messages are compiled in batches. `tools/build_bench/` measures both builds (see its README).

Every change can be switched off from the command line: `-DS10_UNITY_BUILD=OFF` one file per translation unit, `-DS10_ENDPOINT_BATCH_SIZE=N` puts N files with an rclcpp endpoint in one translation unit (default 2), `-DS10_GENERIC_ENDPOINTS=ON` makes the endpoints through the subscription and the publisher of rclcpp that take a topic name and a type name instead of a message type (`interface/robot/hardware/dds_endpoints.hpp`), so that rclcpp is instantiated once for all topics instead of once per message type; the callbacks still get the messages of their types, and the compiler has far less to optimize. It changes the code that is compiled, so whether it is within the rules of the bounty is for DeepRobotics to say; `-DS10_DDS_LAYER_UNITS=N` puts the other five files of the DDS interface layer in N translation units (default `auto`: one unit where fewer than eight processors are available, as measured on the four cores of the bench; one file per unit from eight on, an estimate for the S10), and `-DS10_DDS_LAYER_SPLIT=ON` is that with N = 5, `-DS10_BIG_CORES=AUTO` (or a list of CPUs for `taskset`, for example `4-7`) has the DDS interface layer, whose files are the longest of the build, compiled on the big cores only; the onboard computer has four of them beside four little ones, and the official command starts eight jobs at a time (off by default: an experiment for a measurement on the robot), `-DROSIDL_BATCH=OFF` runs the rosidl generators as before, `-DROSIDL_BATCH_AT_CONFIGURE=OFF` generates the headers by the build rule instead of while configuring, `-DROSIDL_LOOKUPS_ONCE=OFF` makes every generator module look the interpreter and the IDL files up again, `-DDRDDS_UNITY_BUILD=OFF` compiles the generated code one file per unit, and `-DDRDDS_WITH_S10_INTERFACES=OFF` makes `s10_sdk_deploy` compile the DDS interface layer itself.
