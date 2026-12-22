// The precompiled header of the DDS interface layer: rclcpp, as every file of
// the layer includes it. It is compiled once by the package s10_control_core
// while drdds is being configured and its code generated
// (src/s10_control_core/cmake/s10_control_core.cmake), and the layer takes it
// from there through its include path (src/drdds/cmake/s10_dds_interfaces.cmake).
// Creating a publisher or a subscription makes the compiler instantiate the
// templates of rclcpp for the message type; what that takes does not depend on
// the build, but parsing rclcpp does: two seconds in every translation unit
// on the arm64 runner of the bench, a fifth of the time of a unit.
#pragma once

#include <rclcpp/rclcpp.hpp>
