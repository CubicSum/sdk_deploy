/**
 * @file state_machine_base.cpp
 * @brief definitions of StateMachineBase::Run and StateMachineBase::RunThread
 * @author DeepRobotics
 * @version 1.0
 * @date 2026-12-21
 *
 * @copyright Copyright (c) 2026  DeepRobotics
 */

#include "state_machine_base.h"
#include <rclcpp/context.hpp>    // rclcpp::ok()
#include <rclcpp/executors.hpp>  // rclcpp::spin()

void StateMachineBase::Run() {
    run_thread_ = std::thread(&StateMachineBase::RunThread, this);
    rclcpp::spin(ri_ptr_->get_node());

    if (run_thread_.joinable()) 
        run_thread_.join();
}

void StateMachineBase::RunThread() {
    set_timer.time_init(5);
    startTime = set_timer.get_start_time();

    while (rclcpp::ok()) {
        if (set_timer.time_interrupt()) {
            ri_ptr_->RefreshRobotData();

            current_controller_->Run();

            if (current_controller_->LoseControlJudge()){
                next_state_name_ = StateName::kJointDamping;
            } 
            else {
                next_state_name_ = current_controller_->GetNextStateName();
            }

            if (next_state_name_ != current_state_name_) {
                current_controller_->OnExit();
                std::cout << current_controller_->state_name_ << " ------------> ";
                current_controller_ = GetStateControllerPtr(next_state_name_);
                std::cout << current_controller_->state_name_ << std::endl;
                current_controller_->OnEnter();
                current_state_name_ = next_state_name_;
            }
            ++run_cnt_;
        }
    }
}
