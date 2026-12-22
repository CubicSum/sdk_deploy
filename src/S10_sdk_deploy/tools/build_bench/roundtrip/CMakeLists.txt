# The round trip through the endpoints of the S10 DDS interface layer (see
# roundtrip.cpp): built against the installed workspace under test, with the
# source tree of the SDK for the header of the endpoints.
#   -DS10_SDK_DIR=<the S10_sdk_deploy source directory>  (required)
cmake_minimum_required(VERSION 3.10)
project(s10_endpoint_roundtrip CXX)

find_package(ament_cmake REQUIRED)
find_package(rclcpp REQUIRED)
find_package(std_msgs REQUIRED)
find_package(drdds REQUIRED)

add_executable(roundtrip roundtrip.cpp)
target_include_directories(roundtrip PRIVATE "${S10_SDK_DIR}" "${S10_SDK_DIR}/interface/robot")
ament_target_dependencies(roundtrip rclcpp std_msgs drdds)
# the factories of the endpoints (the library is compiled with the same
# definition of the endpoints as this test gets from its header)
target_link_libraries(roundtrip drdds::s10_dds_interfaces)
