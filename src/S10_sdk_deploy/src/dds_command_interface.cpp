/**
 * @file dds_command_interface.cpp
 * @brief definitions of the DDS user command interface
 * @author DeepRobotics
 * @version 2.0
 * @date 2026-12-21
 *
 * @copyright Copyright (c) 2026  DeepRobotics
 */

#include "dds_command_interface.hpp"
#include "hardware/dds_endpoints.hpp"

#include <functional>

// 静态成员初始化（G20 + G12 兼容映射）
std::unordered_map<std::string, KeyCode> DdsCommandInterface::keyMap = {
    {"G20_KEY_L1", KeyCode::L1},
    {"G20_KEY_L2", KeyCode::L2},
    {"G20_KEY_R1", KeyCode::R1},
    {"G20_KEY_R2", KeyCode::R2},
    {"G12_KEY_C", KeyCode::L1},
    {"G12_KEY_A", KeyCode::L2},
    {"G12_KEY_B", KeyCode::R1},
    {"G12_KEY_D", KeyCode::R2}};

void DdsCommandInterface::SteerCallback(const drdds::msg::Steer::SharedPtr msg) {
    std::lock_guard<std::mutex> lock(cmd_mutex_);
    // 轴指令映射：参考 basic_server cmdHandle_Steer
    //   x → 前后(forward), y → 左右(side), yaw → 偏航(turnning)
    usr_cmd_->forward_vel_scale = msg->data.x;
    usr_cmd_->side_vel_scale = msg->data.y;
    usr_cmd_->turnning_vel_scale = msg->data.yaw;

    // 周期性打印轴指令（降频）
    static auto last_print = std::chrono::steady_clock::now();
    auto now = std::chrono::steady_clock::now();
    if (std::chrono::duration<double>(now - last_print).count() >= 0.5) {
        last_print = now;
        std::cout << "[DDS] Steer X=" << usr_cmd_->forward_vel_scale
                  << " Y=" << usr_cmd_->side_vel_scale
                  << " Yaw=" << usr_cmd_->turnning_vel_scale << std::endl;
    }
}

void DdsCommandInterface::KeyCallback(const std_msgs::msg::String::SharedPtr msg) {
    std::lock_guard<std::mutex> lock(cmd_mutex_);
    const std::string& keyStr = msg->data;
    std::cout << "[DDS] Key: " << keyStr << std::endl;

    if (keyMap.count(keyStr)) {
        KeyCode code = keyMap[keyStr];
        switch (code) {
            case KeyCode::L1:
                if (msfb_->GetCurrentState() == RobotMotionState::WaitingForStand
                    || msfb_->GetCurrentState() == RobotMotionState::LieDown) {
                    usr_cmd_->target_mode = uint8_t(RobotMotionState::StandingUp);
                    std::cout << "[DDS][MODE] Standing Up" << std::endl;
                }
                break;
            case KeyCode::L2:
                if (msfb_->GetCurrentState() == RobotMotionState::StandingUp) {
                    usr_cmd_->target_mode = uint8_t(RobotMotionState::RLControlMode);
                    std::cout << "[DDS][MODE] RL Control" << std::endl;
                }
                break;
            case KeyCode::R1:
                if (msfb_->GetCurrentState() == RobotMotionState::StandingUp
                    || msfb_->GetCurrentState() == RobotMotionState::RLControlMode) {
                    usr_cmd_->target_mode = uint8_t(RobotMotionState::LieDown);
                    std::cout << "[DDS][MODE] Lie Down" << std::endl;
                }
                break;
            case KeyCode::R2:
                usr_cmd_->target_mode = uint8_t(RobotMotionState::JointDamping);
                std::cout << "[DDS][MODE] Joint Damping" << std::endl;
                break;
            default:
                break;
        }
    }
}

DdsCommandInterface::DdsCommandInterface(RobotName robot_name) : UserCommandInterface(robot_name) {
    std::memset(usr_cmd_, 0, sizeof(UserCommand));
}

DdsCommandInterface::~DdsCommandInterface() {
    Stop();
}

void DdsCommandInterface::SetNode(std::shared_ptr<rclcpp::Node> node) {
    node_ = node;
}

void DdsCommandInterface::Start() {
    if (!node_) {
        std::cerr << "[DDS] Error: node not set! Call SetNode() first." << std::endl;
        return;
    }

    // one translation unit per topic, see dds_endpoints.hpp
    // 订阅 /STEER 话题（轴指令），参考 basic_server 发出端
    steer_sub_ = s10_dds::MakeSteerSubscription(*node_, 10,
        [this](drdds::msg::Steer::SharedPtr msg) { SteerCallback(msg); });

    // 订阅 /GAMEPAD_KEY 话题（按键），参考 basic_server 发出端
    key_sub_ = s10_dds::MakeGamepadKeySubscription(*node_, 10,
        [this](std_msgs::msg::String::SharedPtr msg) { KeyCallback(msg); });

    std::cout << "\n╔════════════════════════════════════════════════╗\n"
              << "║              DDS COMMAND INTERFACE              ║\n"
              << "╚════════════════════════════════════════════════╝\n"
              << "  Topics:\n"
              << "    /STEER      → x=Forward, y=Side, yaw=Yaw\n"
              << "    /GAMEPAD_KEY → key name string\n"
              << "  Keys: L1=Stand  L2=RL Ctrl  R1=Lie Down  R2=Damping\n"
              << "\n";
}

void DdsCommandInterface::Stop() {
    if (steer_sub_) steer_sub_.reset();
    if (key_sub_) key_sub_.reset();
    usr_cmd_->forward_vel_scale = 0.0f;
    usr_cmd_->side_vel_scale = 0.0f;
    usr_cmd_->turnning_vel_scale = 0.0f;
}

UserCommand* DdsCommandInterface::GetUserCommand() {
    return usr_cmd_;
}
