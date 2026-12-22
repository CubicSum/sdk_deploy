/**
 * @file quadruped_state_machine.hpp
 * @brief for robot to switch control state by user command input
 * @author DeepRobotics
 * @version 1.0
 * @date 2025-11-07
 * 
 * @copyright Copyright (c) 2025  DeepRobotics
 * 
 */
#pragma once

#include "state_base.h"
#include "state_machine_base.h"

// The interfaces and the states are only created in qw_state_machine.cpp;
// here their names are enough, so that main.cpp does not have to parse
// rclcpp and every interface just to start the state machine.
class S10Interface;
class DdsCommandInterface;
class KeyboardInterface;
class GamepadInterface;
class UdpServer;

namespace qw{
class IdleState;
class StandUpState;
class JointDampingState;
class RLControlState;
class LieDownState;

class QwStateMachine : public StateMachineBase{
private:

    std::shared_ptr<StateBase> idle_controller_;
    std::shared_ptr<StateBase> standup_controller_;
    std::shared_ptr<StateBase> rl_controller_;
    std::shared_ptr<StateBase> joint_damping_controller_;
    std::shared_ptr<StateBase> car_move_controller_;
    std::shared_ptr<StateBase> liedown_controller_;

    std::shared_ptr<UdpServer> udp_server_;

public:
    const RobotName robot_name_;
    const RemoteCommandType remote_cmd_type_;

    QwStateMachine(RobotName robot_name, RemoteCommandType rct):StateMachineBase(RobotType::QuadrupedWheel),
    robot_name_(robot_name),
    remote_cmd_type_(rct) {}
    ~QwStateMachine(){}

    void Start();

    std::shared_ptr<StateBase> GetStateControllerPtr(StateName state_name);

    void Stop();

};
};
