## Information
Mercury 2:
- High speed signaling: 3.3v, 9 pins
- Level shifted signaling: 5v, 40 pins
- Power: 5v, 3.3V, ground
Nexys A7 Pmod JB
- Signaling: 3.3v through 200Ohm, 8 pins
- Clock capable pin: JB10 is the P (or single) side of a true clock capable pin
- Power 3.3V, ground

## Requirements
- Clock in must be JB10

## Part changes

### 11-13-26
Relays pull 132mA while Pmod is limited to 100mA semi officialy according to [https://digilent.com/reference/_media/reference/pmod/pmod-interface-specification-1_2_0.pdf](https://digilent.com/reference/_media/reference/pmod/pmod-interface-specification-1_2_0.pdf)
TI makes parts that are fit for purpose [https://www.lcsc.com/product-detail/C2652454.html](https://www.lcsc.com/product-detail/C2652454.html) but they are out of stock and have LED which is out of scope, using to find parts with similar specs.
Specs chosen to filter by:
- Category: Analog Switches, Multiplexers
- Features: Bidirectional analog channel, not Level shifting
- Channels: 4 

### ~11-20-26
- Jack: Quad magnetics
- Send: instead of LVDS, rail to rail as difference is from magnetics and maximum voltage is needed for Nexys
- Recive: instead of LVDS simply differential reciver, less specific specs
- Terminations: keeping 100Ohm like LVDS, seems sensible
