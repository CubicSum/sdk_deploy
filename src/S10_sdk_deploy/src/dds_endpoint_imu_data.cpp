/**
 * @file dds_endpoint_imu_data.cpp
 * @brief subscription to /IMU_DATA
 * @author DeepRobotics
 * @version 1.0
 * @date 2026-12-22
 *
 * @copyright Copyright (c) 2026  DeepRobotics
 */

#include "hardware/dds_endpoints.hpp"

namespace s10_dds {

SubscriptionOf<drdds::msg::ImuData> MakeImuDataSubscription(
    rclcpp::Node& node, const rclcpp::QoS& qos, ImuDataCallback callback) {
#ifdef S10_DDS_GENERIC_ENDPOINTS
    return MakeSubscription<drdds::msg::ImuData>(node, "/IMU_DATA", "drdds/msg/ImuData", qos, std::move(callback));
#else
    return node.create_subscription<drdds::msg::ImuData>("/IMU_DATA", qos, std::move(callback));
#endif
}

}  // namespace s10_dds
