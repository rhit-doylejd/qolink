# QOLink Protocol Specification

*Version 1, 2026-12-6*

This document defines the QOLink protocol. QOLink is an avionics-inspired point-to-point link between identical endpoints. All traffic is sent as fixed-size frames in one of three priority classes. In the OSI model, QOLink fulfills the duties of the Link and Physical layers. The protocol can be broken down into 4 sub-layers: Arbitration, Framing, Encoding, and Physical. The first 3 layers correspond to the Link layer of the OSI model; the Physical layer corresponds to the OSI model's physical layer. The data that the link receives must be in chunks of 32 bytes, referred to here as datagrams. Each datagram must be labeled with a priority class. QOLink has 3 priority classes:

| Class             | High                    | Medium               | Low                 |
|-------------------|-------------------------|----------------------|---------------------|
| Maximum Latency   | 3.43 ms                 | 20.61 ms             | 164.86 ms           |
| Minimum Data Rate | 1193 kbps               | 198.8 kbps           | 99.38 kbps          |
| Purpose           | Time-sensitive sensor data | Routine sensor data | Bulk data transfers |

---

## Arbitration Layer

The arbitration layer handles the allocation of link bandwidth to different priority classes. The link bandwidth is allocated via a slot cycle: each class gets slots to send a datagram according to the table below.

| Slot  | 0 | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 | 10 | 11 | 12 | 13 | 14 | 15 |
|-------|---|---|---|---|---|---|---|---|---|---|----|----|----|----|----|----|
| Class | C | H | H | H | M | H | H | H | L | H | H  | H  | M  | H  | H  | H  |

H = high, M = medium, L = low, C = control frame

If there is no datagram ready to send for the selected class in its slot time, the highest priority datagram available may take the slot. A control frame is sent every cycle (see framing layer).

The arbitration layer also handles flow control, which is credit based: each end of the link advertises the amount of space in the receive buffer of each class via a control frame. The sender will only send datagrams of a certain priority if the receive buffer has enough space.

Buffer size (in datagrams):

|         | High | Medium | Low |
|---------|------|--------|-----|
| Send    | 16   | 16     | 64  |
| Receive | 32   | 16     | 16  |

---

## Framing Layer

The framing layer encapsulates raw data with relevant metadata. All data is ordered most-significant bit first.

Data frame:

| header | TX delay | datagram | FCS     |
|--------|----------|----------|---------|
| 1 byte | 3 bytes  | 32 bytes | 4 bytes |

Header fields:

| class  | sequence |
|--------|----------|
| 2 bits | 6 bits   |

Class: b00 Low, b01 Medium, b10 High, b11 Control

TX delay: the delay over the TX end of the link (see latency measurement)

FCS (Frame Check Sequence): CRC-32 with polynomial 0x04C11DB7

Control frames carry link metadata. The amount of space available in the receive buffer of each priority class is referred to as the "window" of that priority class.

Control frame payload:

| high window | medium window | low window | reference time | reserved (zero) |
|-------------|---------------|------------|----------------|-----------------|
| 1 byte      | 1 byte        | 1 byte     | 8 bytes        | 21 bytes        |

Each end of the link also sends its reference time in units of 80 ns ticks, allowing the other end of the link to recover line delay (see latency measurement).

---

## Encoding Layer

The encoding layer transforms frames into a serial bitstream. Framed data is Manchester encoded per IEEE 802.3 standard (low-to-high = 1, high-to-low = 0). When no packets are being sent, the encoding layer transmits an IDLE pattern: alternating 1's and 0's. When a packet arrives from the framing layer, the encoder sends a 2-bit START symbol: JK, where J and K represent Manchester violations. J represents a high bit and K represents a low bit (no mid-bit transition).

After sending the START symbol, the encoder will send 1 frame. A START symbol must be sent before every frame.

---

## Physical Layer

The signal is sent over Cat5e cable using LVDS at a baud rate of 4 Mbaud. The 4 differential pairs are allocated to: data out, data in, clock out, and clock in.

---

## Latency Measurement

QOLink has built-in latency measurement. Timestamps are captured for every datagram at 4 points in the link:

| Timestamp           | Captured                                                              |
|---------------------|-----------------------------------------------------------------------|
| Timestamp A (TS_A)  | Upon queueing of a datagram in the appropriate TX buffer              |
| Timestamp B (TS_B)  | Upon putting the first bit of the start symbol on the physical line   |
| Timestamp C (TS_C)  | Upon receipt of the first bit of the start symbol at the receiving end |
| Timestamp D (TS_D)  | Upon queuing of a datagram in the appropriate RX buffer               |

Timestamps are captured with 80 ns resolution.

```
TX delay = TS_B − TS_A
RX delay = TS_D − TS_C
```

Line delay is updated once per slot cycle at the receiving end of the link. Each end calculates the line delay as:

```
Line delay = [Local reference time] − [Received reference time] − TX delay − RX delay
```

Total latency is calculated at the receiving end of the link:

```
Total latency = TX delay + Line delay + RX delay
```
