/**
 * @file dds_endpoints.hpp
 * @brief the rclcpp publishers and subscriptions of the S10 DDS interfaces,
 *        one translation unit each
 * @author DeepRobotics
 * @version 1.0
 * @date 2026-12-22
 *
 * @copyright Copyright (c) 2026  DeepRobotics
 *
 */

#pragma once

#include <functional>
#include <memory>

#include "rclcpp/node.hpp"
#include "rclcpp/publisher.hpp"
#include "rclcpp/subscription.hpp"
#include "rclcpp/qos.hpp"

#include "drdds/msg/battery_data.hpp"
#include "drdds/msg/imu_data.hpp"
#include "drdds/msg/joints_data.hpp"
#include "drdds/msg/joints_data_cmd.hpp"
#include "drdds/msg/steer.hpp"
#include "std_msgs/msg/string.hpp"

// Creating a publisher or a subscription of a message type makes the compiler
// instantiate the rclcpp templates for that type, which takes several seconds
// per topic. Each factory below lives in its own translation unit so that the
// topics are compiled in parallel instead of one after the other.
namespace s10_dds {

using JointsDataCallback = std::function<void(drdds::msg::JointsData::SharedPtr)>;
using ImuDataCallback = std::function<void(drdds::msg::ImuData::SharedPtr)>;
using BatteryDataCallback = std::function<void(drdds::msg::BatteryData::SharedPtr)>;
using SteerCallback = std::function<void(drdds::msg::Steer::SharedPtr)>;
using GamepadKeyCallback = std::function<void(std_msgs::msg::String::SharedPtr)>;

/// Publisher of /JOINTS_CMD (DdsInterface).
rclcpp::Publisher<drdds::msg::JointsDataCmd>::SharedPtr MakeJointsCmdPublisher(
    rclcpp::Node& node, const rclcpp::QoS& qos);

/// Subscription to /JOINTS_DATA (DdsInterface).
rclcpp::Subscription<drdds::msg::JointsData>::SharedPtr MakeJointsDataSubscription(
    rclcpp::Node& node, const rclcpp::QoS& qos, JointsDataCallback callback);

/// Subscription to /IMU_DATA (DdsInterface).
rclcpp::Subscription<drdds::msg::ImuData>::SharedPtr MakeImuDataSubscription(
    rclcpp::Node& node, const rclcpp::QoS& qos, ImuDataCallback callback);

/// Subscription to /BATTERY_DATA (DdsInterface).
rclcpp::Subscription<drdds::msg::BatteryData>::SharedPtr MakeBatteryDataSubscription(
    rclcpp::Node& node, const rclcpp::QoS& qos, BatteryDataCallback callback);

/// Subscription to /STEER (DdsCommandInterface).
rclcpp::Subscription<drdds::msg::Steer>::SharedPtr MakeSteerSubscription(
    rclcpp::Node& node, const rclcpp::QoS& qos, SteerCallback callback);

/// Subscription to /GAMEPAD_KEY (DdsCommandInterface).
rclcpp::Subscription<std_msgs::msg::String>::SharedPtr MakeGamepadKeySubscription(
    rclcpp::Node& node, const rclcpp::QoS& qos, GamepadKeyCallback callback);

}  // namespace s10_dds
