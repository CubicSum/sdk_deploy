# S10 SDK build bench

Measures the two numbers of 开源悬赏2 for one `S10_sdk_deploy` source tree, with the
same command the SDK README documents:

| Measurement | What is done |
| --- | --- |
| A: full build | `colcon build --packages-up-to s10_sdk_deploy --cmake-args -DBUILD_PLATFORM=<platform>` from a clean `build/ install/ log/` |
| B: kp / kd rebuild | change kp `80 -> 82` and kd `2 -> 2.2` only, keep the build directory, run the same command again |

Each round copies `drdds` and `S10_sdk_deploy` into a fresh workspace, so the
tree passed with `--src` is never modified. After every build a small probe runs
the policy for 200 steps and checks the PD gains it applies (80 / 2 after the
full build, 82 / 2.2 after the change). The make steps of the rebuild are
recorded to show which files were compiled again.

## On the robot (or any board with ROS 2 installed)

The scripts are in this branch only, so run them from here for both trees:

```bash
source /opt/ros/$ROS_DISTRO/setup.bash          # jazzy on the S10
git clone -b perf/s10-build-bounty2 <this repository> && cd sdk_deploy
git worktree add ../sdk_deploy-base aebe93a7     # the original SDK
B=src/S10_sdk_deploy/tools/build_bench

# original SDK: kp / kd live in run_policy/s10_policy_runner.hpp
bash $B/bench.sh --src ../sdk_deploy-base/src --mode baseline --tag baseline --out ~/bench-out

# optimized SDK: kp / kd live in run_policy/s10_policy_gains.cpp
bash $B/bench.sh --src src --mode candidate --tag candidate --out ~/bench-out

python3 $B/summarize.py < ~/bench-out/results.tsv
```

`results.tsv` has the wall time and the CPU time (user + system of everything
colcon started) of every build; `results.tsv`, `summary.md` and `logs/` are
what a comparison needs.

Options: `--rounds N` (default 3), `--jobs N` to pin the parallel jobs for both
trees (default: all CPUs, as colcon does), `--platform arm|x86` (default `arm`),
`--trace` to log the start and wall time of every compiler and Python call and
to have CMake write a profile of its configure run (`build/<package>/cmake-profile.json`),
`--keep` to keep the workspaces, `--cmake-arg <argument>` (repeatable) to pass
extra CMake arguments, for example `-DS10_PCH=OFF` or `-DS10_UNITY_BUILD=OFF`.
With `--cmake-arg` the build command is no longer the official one: such a run
is an experiment, not the bounty's measurement. Results are appended to
`<out>/results.tsv`, logs go to `<out>/logs/`.
`python3 tools/build_bench/timeline.py < <cc log>` turns a trace into the
timeline of a build: what ran when, how much ran in parallel, and when nothing
timed was running. `python3 tools/build_bench/cmake_profile.py <
build/drdds/cmake-profile.json` shows which CMake calls took the time of
configuring.

Run the same options for the baseline and the candidate tree, and run neither
with a warm compiler cache: `ccache` in `PATH` is reported with a warning.

### The switches, on the robot

The defaults of this branch were chosen for the S10 (four big and four little
cores) from measurements on four equal cores, which cannot tell every choice
apart. `robot_matrix.sh` measures the baseline, the candidate as it is, and the
candidate with each switch that a default depends on:

```bash
bash $B/robot_matrix.sh ../sdk_deploy-base/src src ~/bench-out     # about half an hour
```

| Tag | Switch | What it tells |
| --- | --- | --- |
| `dds_pch` | `-DS10_DDS_PCH=ON` | `s10_control_core` precompiles rclcpp for the files with an endpoint while drdds is configured; on the four cores of the runner this cost more than it saved, with eight cores it might not |
| `batch3` | `-DS10_ENDPOINT_BATCH_SIZE=3` | three endpoint files per translation unit: less CPU, two longer units |
| `shared_endpoints` | `-DS10_GENERIC_ENDPOINTS=ON` | the topics through the subscription and publisher of rclcpp without a message type: rclcpp is not instantiated per message type. Changes the code that is compiled; whether the bounty allows it is for DeepRobotics to say |
| `shared_split` | `-DS10_GENERIC_ENDPOINTS=ON -DS10_DDS_LAYER_SPLIT=ON` | the same, and the other five files of the DDS interface layer one per translation unit |
| `shared_pch` | `-DS10_GENERIC_ENDPOINTS=ON -DS10_DDS_PCH=ON` | the same as `shared_endpoints`, and rclcpp precompiled for the files of the DDS interface layer, which are then the longest compile |
| `batch1_pch` | `-DS10_ENDPOINT_BATCH_SIZE=1 -DS10_PCH_DDS_LAYER=ON` | six endpoint units behind one precompiled header |
| `core_pch` | `-DS10_PCH=ON` | the control core behind a precompiled header for Eigen |
| `lookups_every_time` | `-DROSIDL_LOOKUPS_ONCE=OFF` | every generator module looks the Python interpreter and the IDL files up again |
| `stock_generated` | `-DDRDDS_UNITY_BUILD=OFF` | the generated code one file per translation unit |
| `stock_generators` | `-DROSIDL_BATCH=OFF` | the rosidl generators one process each |

`results.tsv`, `summary.md` and `logs/` (with the timelines of the traced
rounds, `timeline.py`, and where the compiler and CMake spend their time,
`gcc_time.txt`, `cmake_profile_*.txt`) are what a comparison needs.

## In a container (GitHub Actions or locally)

`ci_run.sh` compares a baseline and a candidate tree inside
`ros:jazzy-ros-base` on arm64. It first runs one traced round per tree
(`--trace`, which also fixes `PYTHONHASHSEED` so that generated files are
comparable) and checks with `compare_generated.sh` that the code rosidl
generated for `drdds` is the same in both trees:

```bash
docker run --rm -v "$PWD:/ws" -w /ws \
  -e BASE_SRC=/ws/base/src -e CAND_SRC=/ws/cand/src -e OUT=/ws/bench-out \
  ros:jazzy-ros-base \
  bash /ws/cand/src/S10_sdk_deploy/tools/build_bench/ci_run.sh
```

`.github/workflows/s10-build-bench.yml` does exactly this on every push to a
`perf/**` branch, with the baseline checked out from the upstream commit the
branch is based on. With `QUICK=1` (the workflow sets it for a commit whose
message contains the tag `[quick]`) `ci_run.sh` builds the candidate only,
one traced and one measured round: a look at a change in a few minutes. When
`QUICK=1` and `VARIANT_ARGS` is set (the workflow takes it from a tag
`[args -DS10_PCH=OFF]` in the commit message), the candidate is measured once
more with these CMake arguments, under the tree `variant1_r1`; experiments
are separated by `;` (`[args -DS10_PCH=OFF;-DS10_ENDPOINT_BATCH_SIZE=2]` →
`variant1_r1`, `variant2_r1`).

Container and cloud timings are not S10 timings. They show whether the build
passes on Ubuntu 24.04 / ROS 2 Jazzy / GCC 13, whether kp / kd take effect, and
whether the ratio between the two trees holds on arm64.
