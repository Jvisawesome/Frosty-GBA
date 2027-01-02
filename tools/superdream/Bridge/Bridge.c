#include <string.h>
#include "Bridge.h"
#include "CartridgeText.h"
unsigned portMenuText(uint32_t address, uint8_t stop, uint8_t *out, unsigned capacity) {
    return (unsigned)emeraldMenuText(address, stop, out, capacity);
}
