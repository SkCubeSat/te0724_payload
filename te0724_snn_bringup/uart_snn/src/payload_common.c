#include "payload_common.h"

const char *payload_state_to_str(payload_state_t state)
{
    switch (state) {
    case STATE_BOOTING:      return "BOOTING";
    case STATE_IDLE:         return "IDLE";
    case STATE_RX_IMAGE:     return "RX_IMAGE";
    case STATE_VERIFY_IMAGE: return "VERIFY_IMAGE";
    case STATE_PROCESSING:   return "PROCESSING";
    case STATE_RESULT_READY: return "RESULT_READY";
    case STATE_SENDING_RESULT:return "SENDING_RESULT";
    case STATE_ERROR:        return "ERROR";
    default:                 return "UNKNOWN";
    }
}
