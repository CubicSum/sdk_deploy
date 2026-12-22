/**
 * @file dds_command_interface.hpp
 * @brief DDS-based user command interface via ROS 2 topic subscription
 *        参考 basic_server 发出端，订阅 /STEER 和 /GAMEPAD_KEY 话题
 * @author DeepRobotics
 * @version 2.0
 * @date 2026-08-27
 *
 * @copyright Copyright (c) 2026  DeepRobotics
 *
 */
#pragma once

#include "user_command_interface.h"
#include "drdds/msg/steer.hpp"
#include "std_msgs/msg/string.hpp"
#include "rclcpp/rclcpp.hpp"
#include "hardware/dds_endpoints.hpp"

#include <chrono>
#include <cstring>
#include <iostream>
#include <mutex>
#include <string>
#include <unordered_map>

using namespace interface;
using namespace types;

class DdsCommandInterface : public UserCommandInterface {
private:
    rclcpp::Node::SharedPtr node_;
    s10_dds::SubscriptionOf<drdds::msg::Steer> steer_sub_;
    s10_dds::SubscriptionOf<std_msgs::msg::String> key_sub_;

    std::mutex cmd_mutex_;

    // 按键名 → KeyCode 映射（与 gamepad_interface 保持一致，兼容 G20/G12）
    static std::unordered_map<std::string, KeyCode> keyMap;

    void SteerCallback(const drdds::msg::Steer::SharedPtr msg);

    void KeyCallback(const std_msgs::msg::String::SharedPtr msg);

public:
    DdsCommandInterface(RobotName robot_name);

    ~DdsCommandInterface();

    /**
     * @brief 设置 ROS 2 节点（需在 Start 前调用）
     * @param node  共享的 rclcpp 节点指针
     */
    void SetNode(rclcpp::Node::SharedPtr node);

    void Start();

    void Stop();

    UserCommand* GetUserCommand();
};
