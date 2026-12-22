/**
 * @file dds_endpoint_joints_cmd.cpp
 * @brief publisher of /JOINTS_CMD
 * @author DeepRobotics
 * @version 1.0
 * @date 2026-12-22
 *
 * @copyright Copyright (c) 2026  DeepRobotics
 */

#include "hardware/dds_endpoints.hpp"

namespace s10_dds {

PublisherOf<drdds::msg::JointsDataCmd> MakeJointsCmdPublisher(rclcpp::Node& node, const rclcpp::QoS& qos) {
#ifdef S10_DDS_GENERIC_ENDPOINTS
    return node.create_generic_publisher("/JOINTS_CMD", "drdds/msg/JointsDataCmd", qos);
#else
    return node.create_publisher<drdds::msg::JointsDataCmd>("/JOINTS_CMD", qos);
#endif
}

}  // namespace s10_dds
