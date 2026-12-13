# QOLink Ada Driver

The driver lets flight software send and receive 32-byte frames in three
priority classes over a QOLink link. It runs on the NEORV32 soft CPU, is written
in SPARK, and is proved free of run-time errors by GNATprove. Key properties of
the link state machine are also proved.

Design decisions: ADR-0005 (frame), ADR-0006 (credits), ADR-0007 (link state
machine), ADR-0008 (registers), ADR-0009 (single-board bring-up), ADR-0010
(driver API and policies).

## Layout

| Path | What | SPARK |
|------|------|-------|
| `src/qolink/qolink-protocol.ads` | Link state machine, send rules, sequence and error-window checks. Pure logic. | Proved, Gold |
| `src/qolink/qolink-types.ads` | Payload, payload ⇄ register words, class field, `RX_Frame`, `Driver_Stats` | Proved, Gold |
| `src/qolink/qolink-registers.ads` | Register map at `0xF000_0000` (ADR-0008 + 0x6C) | Proved |
| `src/qolink/qolink-driver.ads` | **The driver API** | Proved, Silver + contracts |
| `src/neorv32/neorv32-mtime.ads` | CPU clock (CLINT `MTIME`) | Spec only |
| `src/qolink/qolink-bringup_registers.ads` | Old byte-FIFO map, for `loopback_test` on the old bitstream only | No |
| `src/test_support/` | Shared test code: console, link tests, round-trip test | `round_trip_format` proved |
| `apps/<name>/<name>.adb` | One main program per app | No |

## Using the driver

```ada
with QOLink.Driver;   use QOLink.Driver;
with QOLink.Protocol; use QOLink.Protocol;
with QOLink.Types;    use QOLink.Types;
...
Initialize (Loopback => False);            -- real link
Wait_Until_Up (Timeout_Ms => 1_000, Link_Up => Ok);

loop
   Poll;                                   -- every few ms: advances the link state
   Send (High, Data, Sent);                -- never blocks
   case Sent is
      when OK         => null;
      when No_Room    => null;             -- TX FIFO full: try again later
      when Link_Down | Not_Ready => null;  -- wait for Up
      when Link_Fault => Reset_Link;       -- the only way out of Fault
   end case;

   Receive_Next (Frame, Got);              -- highest-priority waiting frame
   if Got = OK then
      -- Frame.Class, Frame.Data, Frame.Latency (10 ns ticks),
      -- Frame.Missed, Frame.Sequence_Error
   end if;
end loop;
```

| Subprogram | Does |
|------------|------|
| `Initialize (Loopback)` | Select internal loopback or the real link, reset the link, clear statistics |
| `Reset_Link` | `LINK_CTRL[1]`, discard stale RX frames, restart sequence checking and the error window. The only way out of `Fault`. |
| `Set_Loopback (Enabled)` | Change `LINK_CTRL[0]` without a reset |
| `Poll` | Read `LINK_STATUS` and `ERROR_COUNTS`, advance the state machine |
| `State` | `Down`, `Waiting_For_Partner`, `Up` or `Fault`, as of the last `Poll` |
| `Send (Class, Data, Result)` | Commit one frame, or return why not. Never blocks. |
| `Receive (Class, Frame, Result)` | Oldest frame of one class, or `Empty` |
| `Receive_Next (Frame, Result)` | Oldest frame of the highest-priority class that has one |
| `Wait_Until_Up (Timeout_Ms, Link_Up)` | Poll until `Up`, `Fault` or timeout |
| `Get_Stats (Stats)` | Counters, per-class latency min/sum/max, live credits, error counts, D_wire |

**What GNATprove guarantees** (`alr exec -- make prove`, currently 139/139 checks):

- `Send` returns `OK` only when the link is `Up`. In any other state it writes no TX
  register and returns `Link_Down`, `Not_Ready` or `Link_Fault`.
- `Send`, `Receive` and `Receive_Next` never change the link state.
- `Fault` is left only through `Reset_Link` or `Initialize`.
- A payload survives the trip through the payload registers byte for byte.
- Sequence gaps are counted correctly modulo 64, and the error window is correct
  when the 16-bit hardware counters wrap.
- There are no run-time errors in the driver, Protocol, Types or Registers.

The driver checks `TX_STATUS` before every `TX_COMMIT` and `RX_STATUS` before
every `RX_POP`, so it never causes a bus error.

## Apps

Select an app with `APP`. Build a hardware image with `alr exec -- make hw APP=<app>`,
or a simulation image with `make sim APP=<app>`. Rebuilding the bitstream picks up
the image.

| App | Boards | Needs | Purpose |
|-----|--------|-------|---------|
| `scratch_test` | 1 | any bitstream | Bus sanity check (SCRATCH register) |
| `loopback_test` | 1 | **old** byte-FIFO bitstream | Old bring-up test; delete with `Bringup_Registers` |
| `link_test` | 1 | ADR-0008 bitstream | Internal loopback: Down → Up, all classes intact and in order, priority, back-pressure, fault and reset |
| `external_loopback_test` | 1 | + TX→RX jumper | Same tests through the pins; asks you to pull and refit the jumper |
| `round_trip_self` | 1 | ADR-0008 bitstream | The two-board ping/echo exchange on one board (echoes its own pings) |
| `round_trip_ping` | 2 (board A) | + cable to B | 1000 pings per class; round-trip time and both one-way latencies |
| `round_trip_echo` | 2 (board B) | + cable to A | Echoes every ping, forever; status every 5 s |

All apps print to the USB-UART at 115200 baud and end with `PASS` or `FAIL`. The
exception is `round_trip_echo`, which never ends.

## Two-board round trip

1. Get `link_test` passing on one board, in simulation and then on the board.
   Then get `round_trip_self` passing. This proves the driver, the register block
   and the ping/echo software before any cable is involved.
2. Wire the boards together: A's link TX to B's link RX, B's link TX to A's link RX,
   **and a common ground**. The pins are not assigned yet (see the gateware list).
3. Program board A with `make hw APP=round_trip_ping` and board B with
   `make hw APP=round_trip_echo`. Open both UARTs.
4. Reset both boards, in either order. Each prints `waiting for partner` once a
   second until the link is Up.
5. Board A pings High, then Medium, then Low, and prints for each class:
   ```
   High: 1000/1000 OK, timeouts 0, late 0, bad 0, send failures 0
       round trip min ..., avg ..., max ...
       A -> B     min ..., avg ..., max ...
       B -> A     min ..., avg ..., max ...
   ```
   `A -> B` + `B -> A` should be a little less than `round trip`. The difference is
   software time on both boards. Expect one-way latencies around one frame time
   (26 µs) plus D_wire.

If a link faults during the run, both apps reset it and carry on. The resets are
counted in the output.

## Settings to change when the specs are final

| Setting | Where | Now |
|---------|-------|-----|
| Error threshold and window | `Error_Limit`, `Error_Window_Ticks` in `qolink-protocol.ads` | 8 errors / 100 ms |
| Credit window (sequence-error gap) | `Credit_Window` in `qolink-protocol.ads` | 16 |
| Register offsets and bit fields | `qolink-registers.ads` | ADR-0008 + 0x6C |
| Payload byte order | `Lane` / `Pack` in `qolink-types.ads` | little-endian, word 0 = bytes 0..3 |
| Round-trip rounds and timeouts | `round_trip.ads` | 1000 per class, 20 ms |
| Bring-up timeout | `Up_Timeout_Ms` in `link_tests.adb` | 100 ms |

After any change, run `alr exec -- make prove`. It must still report no unproved
checks.

## What the gateware must provide

The driver is complete against this list. Nothing below exists in `hw/rtl` yet.

1. **`qolink_regs.v` with the ADR-0008 map plus 0x6C**, and an updated
   `qolink_regs_tb.v`.
   - `TX_COMMIT` and `RX_POP` take the class in `[1:0]`.
   - A pop latches `RX_PAYLOAD`, `RX_META`, `RX_LATENCY` and `RX_DIRECT_LATENCY`
     for the frame popped.
   - No register may change state when it is read.
2. **Byte order:** `TX_PAYLOAD[0]` goes to framer `payload[31:0]` (ADR-0010).
3. **Link reset (`LINK_CTRL[1]`)** restarts each class's framer sequence counter
   at 0 on both sides. Ideally it also flushes the RX FIFOs; the driver flushes
   anyway.
4. **`LINK_STATUS`:**
   - `[0]` signal detected: must clear when loopback is switched off with no
     jumper fitted.
   - `[1]` partner seen: first credit frame received.
   - `[2]` D_wire valid.
   - `[3]` credit timeout.
5. **`ERROR_COUNTS`:** free-running 16-bit counters (they may wrap).
6. **CLINT and 32 KB IMEM:** done in `qolink_cpu.vhd`. Rebuild the bitstream.
7. **Link pins:** TX and RX ports on `qolink_top.v`, assigned to a Pmod header in
   `nexys_a7_100t.xdc`. Use the same pins on both boards.
8. **Build scripts:** `build.tcl` and `run_system_sim.tcl` must read every RTL file
   that `qolink_regs.v` instantiates.

### Stage-0 stand-in (recommended for this week)

A `qolink_regs.v` that implements the full register map but fakes the line is
enough to run `link_test` and `round_trip_self`.
- `TX_COMMIT` pushes into a per-class 256-bit FIFO.
- In loopback the frame moves straight to that class's RX FIFO, with a per-class
  sequence number.
- `LINK_STATUS[0..2]` = `LINK_CTRL[0]`.
- Fixed `D_WIRE` and latency values.

The real framer, encoder and credits can then replace the shortcut without any
driver change.
