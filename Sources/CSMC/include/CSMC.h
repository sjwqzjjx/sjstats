// AppleSMC 用户态接口的参数结构（与 exelban/stats 等开源项目使用的布局一致，大小 80 字节）。

#ifndef CSMC_H
#define CSMC_H

#include <stdint.h>

#define SJ_SMC_KERNEL_INDEX 2
#define SJ_SMC_CMD_READ_BYTES 5
#define SJ_SMC_CMD_READ_INDEX 8
#define SJ_SMC_CMD_READ_KEYINFO 9

typedef struct {
    uint8_t major;
    uint8_t minor;
    uint8_t build;
    uint8_t reserved;
    uint16_t release;
} sj_smc_version;

typedef struct {
    uint16_t version;
    uint16_t length;
    uint32_t cpuPLimit;
    uint32_t gpuPLimit;
    uint32_t memPLimit;
} sj_smc_plimit;

typedef struct {
    uint32_t dataSize;
    uint32_t dataType;
    uint8_t dataAttributes;
} sj_smc_keyinfo;

typedef struct {
    uint32_t key;
    sj_smc_version vers;
    sj_smc_plimit pLimitData;
    sj_smc_keyinfo keyInfo;
    uint8_t result;
    uint8_t status;
    uint8_t data8;
    uint32_t data32;
    uint8_t bytes[32];
} sj_smc_param;

#endif
