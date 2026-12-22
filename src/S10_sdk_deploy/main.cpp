#include "s10_deploy.hpp"

#ifdef USE_SIMULATION
    #define BACKWARD_HAS_DW 1
    #include "backward.hpp"
    namespace backward{
        backward::SignalHandling sh;
    }
#endif

// The state machine is created and run in the library s10_dds_interfaces
// (src/s10_deploy.cpp); this file stays quick to compile.
int main(){
    return s10::RunStateMachine();
}
