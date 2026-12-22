/**
 * @file dds_endpoint_joints_cmd.cpp
 * @brief publisher of /JOINTS_CMD
 * @author DeepRobotics
 * @version 1.0
 * @date 2026-12-22
 *
 * @copyright Copyright (c) 2026 DeepRobotics
 *
 */

#include "hardware/dds_endpoints_detail.hpp"

namespace s10_dds {

Publisher MakeJointsCmdPublisher(rclcpp::Node& node, const rclcpp::QoS& qos) {
#ifdef S10_DDS_GENERIC_ENDPOINTS
    return node.create_generic_publisher("/JOINTS_CMD", "drdds/msg/JointsDataCmd", qos);
#else
    return node.create_publisher<drdds::msg::JointsDataCmd>("/JOINTS_CMD", qos);
#endif
}

void SpinSome(const std::shared_ptr<rclcpp::Node>& node) {
    rclcpp::spin_some(node);
}

void PublishJointsCmd(
    const Publisher& publisher,
    const drdds::msg::JointsDataCmd& message) {
#ifdef S10_DDS_GENERIC_ENDPOINTS
    rclcpp::Serialization<drdds::msg::JointsDataCmd> serialization;
    rclcpp::SerializedMessage serialized;
    serialization.serialize_message(&message, &serialized);
    static_cast<rclcpp::GenericPublisher&>(*publisher).publish(serialized);
#else
    // the publisher MakeJointsCmdPublisher() made, with the allocator rclcpp gives it by default
    static_cast<rclcpp::Publisher<drdds::msg::JointsDataCmd, std::allocator<void>>&>(*publisher)
        .publish(message);
#endif
}

}  // namespace s10_dds
