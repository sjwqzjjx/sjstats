// 内核套接字表（sysctl net.inet.{tcp,udp}.pcblist_n）的导出结构。
// 摘自 Apple XNU 开源代码（APSL 2.0）：bsd/netinet/in_pcb.h、bsd/sys/socketvar.h、
// bsd/netinet/tcp_var.h 的 PRIVATE 部分，即 netstat 使用的同一组定义。
// 名称加 sj_ 前缀，避免与系统头文件冲突。

#ifndef CSOCKETTABLE_H
#define CSOCKETTABLE_H

#include <stdint.h>
#include <sys/types.h>
#include <netinet/in.h>

#define SJ_XSO_SOCKET 0x001
#define SJ_XSO_RCVBUF 0x002
#define SJ_XSO_SNDBUF 0x004
#define SJ_XSO_STATS  0x008
#define SJ_XSO_INPCB  0x010
#define SJ_XSO_TCPCB  0x020

#define SJ_INP_IPV4 0x1
#define SJ_INP_IPV6 0x2

#define SJ_SO_TC_STATS_MAX 4
#define SJ_TCPT_NTIMERS_EXT 4

#pragma pack(4)

struct sj_xinpgen {
    uint32_t xig_len;
    uint32_t xig_count;
    uint64_t xig_gen;
    uint64_t xig_sogen;
};

/// 所有记录共有的头部：长度 + 类型。
struct sj_xgen_n {
    uint32_t xgn_len;
    uint32_t xgn_kind;
};

struct sj_in_addr_4in6 {
    uint32_t ia46_pad32[3];
    struct in_addr ia46_addr4;
};

struct sj_xinpcb_n {
    uint32_t xi_len;
    uint32_t xi_kind;
    uint64_t xi_inpp;
    uint16_t inp_fport;
    uint16_t inp_lport;
    uint64_t inp_ppcb;
    uint64_t inp_gencnt;
    int32_t inp_flags;
    uint32_t inp_flow;
    uint8_t inp_vflag;
    uint8_t inp_ip_ttl;
    uint8_t inp_ip_p;
    union {
        struct sj_in_addr_4in6 inp46_foreign;
        struct in6_addr inp6_foreign;
    } inp_dependfaddr;
    union {
        struct sj_in_addr_4in6 inp46_local;
        struct in6_addr inp6_local;
    } inp_dependladdr;
    struct {
        uint8_t inp4_ip_tos;
    } inp_depend4;
    struct {
        uint8_t inp6_hlim;
        int32_t inp6_cksum;
        uint16_t inp6_ifindex;
        int16_t inp6_hops;
    } inp_depend6;
    uint32_t inp_flowhash;
    uint32_t inp_flags2;
};

struct sj_xsocket_n {
    uint32_t xso_len;
    uint32_t xso_kind;
    uint64_t xso_so;
    int16_t so_type;
    uint32_t so_options;
    int16_t so_linger;
    int16_t so_state;
    uint64_t so_pcb;
    int32_t xso_protocol;
    int32_t xso_family;
    int16_t so_qlen;
    int16_t so_incqlen;
    int16_t so_qlimit;
    int16_t so_timeo;
    uint16_t so_error;
    pid_t so_pgid;
    uint32_t so_oobmark;
    uid_t so_uid;
    pid_t so_last_pid;
    pid_t so_e_pid;
    uint64_t so_gencnt;
    uint32_t so_flags;
    uint32_t so_flags1;
    int32_t so_usecount;
    int32_t so_retaincnt;
    uint32_t xso_filter_flags;
};

struct sj_data_stats {
    uint64_t rxpackets;
    uint64_t rxbytes;
    uint64_t txpackets;
    uint64_t txbytes;
};

struct sj_xsockstat_n {
    uint32_t xst_len;
    uint32_t xst_kind;
    struct sj_data_stats xst_tc_stats[SJ_SO_TC_STATS_MAX];
};

/// 只声明到 t_state，读取时不依赖其后字段。
struct sj_xtcpcb_n_head {
    uint32_t xt_len;
    uint32_t xt_kind;
    uint64_t t_segq;
    int32_t t_dupacks;
    int32_t t_timer[SJ_TCPT_NTIMERS_EXT];
    int32_t t_state;
};

#pragma pack()

#endif
