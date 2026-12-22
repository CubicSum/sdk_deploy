#include "s10_deploy.hpp"

#include <iostream>

#include "quadruped_wheel/qw_state_machine.hpp"
#include <rclcpp/utilities.hpp>  // rclcpp::init(), rclcpp::shutdown()

using namespace types;

namespace s10 {

int RunStateMachine() {
    std::cout << "State Machine Start Running" << std::endl;
    rclcpp::init(0, 0);
    //KeyBoard control
    std::shared_ptr<StateMachineBase> fsm = std::make_shared<qw::QwStateMachine>(RobotName::S10, RemoteCommandType::kKeyBoard);
    //Gamepad control (UDP)
    // std::shared_ptr<StateMachineBase> fsm = std::make_shared<qw::QwStateMachine>(RobotName::S10, RemoteCommandType::kGamepad);
    //DDS control (ROS 2 topic)
    // std::shared_ptr<StateMachineBase> fsm = std::make_shared<qw::QwStateMachine>(RobotName::S10, RemoteCommandType::kDDS);

    fsm->Start();
    fsm->Run();
    fsm->Stop();

    rclcpp::shutdown();
    return 0;
}

}  // namespace s10
