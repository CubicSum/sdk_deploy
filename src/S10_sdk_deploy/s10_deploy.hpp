#pragma once

namespace s10 {

/// Creates and runs the state machine of the deploy program, as main() used to.
/// It lives in the library s10_dds_interfaces, so main() has no header of
/// ROS 2 or of the SDK to parse.
int RunStateMachine();

}  // namespace s10
