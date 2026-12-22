/**
 * @file dds_endpoints.hpp
 * @brief the rclcpp publishers and subscriptions of the S10 DDS interfaces
 * @author DeepRobotics
 * @version 1.0
 * @date 2026-12-22
 *
 * @copyright Copyright (c) 2026 DeepRobotics
 *
 */

#pragma once

#include <functional>
#include <memory>
#include <utility>

#include "rclcpp/qos.hpp"

#include "drdds/msg/battery_data.hpp"
#include "drdds/msg/imu_data.hpp"
#include "drdds/msg/joints_data.hpp"
#include "drdds/msg/joints_data_cmd.hpp"
#include "drdds/msg/steer.hpp"
#include "std_msgs/msg/string.hpp"

// The headers of rclcpp which declare the node, the publisher and the
// subscription take seconds to parse. The six files with the endpoints include
// them (see dds_endpoints_detail.hpp); nothing else does: every endpoint of a
// node is a PublisherBase or a SubscriptionBase of rclcpp, and the interfaces
// hold theirs through these two classes, declared ahead, and get them from the
// factories below.
//
// Creating a publisher or a subscription of a message type makes the compiler
// instantiate the rclcpp templates for that type, which takes several seconds
// per topic. Each factory below lives in its own translation unit so that the
// topics are compiled in parallel instead of one after the other.
//
// The factories come in two forms, chosen at build time:
//
// - typed (the original code): rclcpp::Subscription<M> and rclcpp::Publisher<M>
//   for every message type M.
// - shared (-DS10_DDS_GENERIC_ENDPOINTS): rclcpp's subscription and publisher
//   without a message type (the ones `ros2 topic echo` uses, created by topic
//   name and type name). rclcpp is then instantiated once for all topics, not
//   once per message type: the compiler has far less to optimize. The
//   callbacks still get the message of their type: the factory deserializes
//   it. Topic names, type names and QoS are the same. What is not there: a
//   subscription without a type cannot use the intra-process communication of
//   rclcpp, which this SDK does not enable.
namespace rclcpp {
class Node;
class PublisherBase;
class SubscriptionBase;
}  // namespace rclcpp

namespace s10_dds {

/// A publisher of the node, whatever the type of its topic.
using Publisher = std::shared_ptr<rclcpp::PublisherBase>;
/// A subscription of the node, whatever the type of its topic.
using Subscription = std::shared_ptr<rclcpp::SubscriptionBase>;

using JointsDataCallback = std::function<void(drdds::msg::JointsData::SharedPtr)>;
using ImuDataCallback = std::function<void(drdds::msg::ImuData::SharedPtr)>;
using BatteryDataCallback = std::function<void(drdds::msg::BatteryData::SharedPtr)>;
using SteerCallback = std::function<void(drdds::msg::Steer::SharedPtr)>;
using GamepadKeyCallback = std::function<void(std_msgs::msg::String::SharedPtr)>;

/// Publisher of /JOINTS_CMD (DdsInterface).
Publisher MakeJointsCmdPublisher(rclcpp::Node& node, const rclcpp::QoS& qos);

/// Subscription to /JOINTS_DATA (DdsInterface).
Subscription MakeJointsDataSubscription(
    rclcpp::Node& node, const rclcpp::QoS& qos, JointsDataCallback callback);

/// Subscription to /IMU_DATA (DdsInterface).
Subscription MakeImuDataSubscription(
    rclcpp::Node& node, const rclcpp::QoS& qos, ImuDataCallback callback);

/// Subscription to /BATTERY_DATA (DdsInterface).
Subscription MakeBatteryDataSubscription(
    rclcpp::Node& node, const rclcpp::QoS& qos, BatteryDataCallback callback);

/// Subscription to /STEER (DdsCommandInterface).
Subscription MakeSteerSubscription(
    rclcpp::Node& node, const rclcpp::QoS& qos, SteerCallback callback);

/// Subscription to /GAMEPAD_KEY (DdsCommandInterface).
Subscription MakeGamepadKeySubscription(
    rclcpp::Node& node, const rclcpp::QoS& qos, GamepadKeyCallback callback);

/// Lets the node take one message of each of its subscriptions, as
/// rclcpp::spin_some() does. Defined with the endpoints, so that the code
/// which waits for data does not parse rclcpp for it.
void SpinSome(const std::shared_ptr<rclcpp::Node>& node);

/// Publishes a JointsDataCmd through the publisher of /JOINTS_CMD. It is
/// defined where that publisher is made, so that the code which sends the
/// command does not instantiate the templates of rclcpp for it.
void PublishJointsCmd(
    const Publisher& publisher,
    const drdds::msg::JointsDataCmd& message);

}  // namespace s10_dds
