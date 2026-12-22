// Precompiled once for the translation units of s10_dds_interfaces
// (drdds/cmake/s10_libraries.cmake): the two large headers every file with an
// rclcpp endpoint parses. The control core has its own, with Eigen only
// (cmake/s10_pch_eigen.hpp), which builds in a quarter of the time.
#include <Eigen/Dense>
#include <rclcpp/rclcpp.hpp>
