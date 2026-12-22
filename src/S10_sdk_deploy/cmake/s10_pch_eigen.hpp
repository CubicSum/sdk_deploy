// Precompiled once for the translation units of s10_control_core
// (drdds/cmake/s10_libraries.cmake): Eigen is the large header every file of
// the control core parses. rclcpp is left out on purpose: only two of its
// files use it, and building this header takes a quarter of the time of the
// one with rclcpp (cmake/s10_pch.hpp), so the control core compiles while
// that one is still being built.
#include <Eigen/Dense>
