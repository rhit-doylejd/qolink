## Using board files:
### Editing setup:
requires standard global kicad parts library  
get `easyeda2kicad` python script  
new part: `easyeda2kicad --lcsc_id CX --full --output jlc` from this dir  

### PCB ordering:
Thinking of switching to only use the 'Fabrication Toolkit' plugin  
Hit `B` in the PCB editor to make sure the ground pour is added.  
In PCB editor File > Fabrication Outputs... >  
- Bill of Materials
- Generate Placement Files
  * Format: CSV
- Generate Gerber
  * Gerber options
    + Use Protel filename extentions: Off
    + Generate Gerber job file
    + Plot
  * Generate Drill Files
    + Use alternate drill mode for oval holes: On
    + Generate
On JLCPCB Order form:

## Design though proces

## Differential and "high speed" signals resource
[](https://s3vi.ndc.nasa.gov/ssri-kb/static/resources/High-Speed%20PCB%20Design%20Guide.pdf)

### Data rate attenuation
~Min data rate: 10Mbaud -> 4Mbaud  
Cuts voltage in half at DC (-6.9dB), -3dB poinit at minimum data rate, higher datarates attenuate signals more at higher data rates. Capacitors changed from 15 to 40pF, -3dB point calculations  
- 10^-6 (1MHz/1Hz) / (2*pi * 1kOhm * 15 pF) = 10.61032954 Mbaud  
- 10^-6 (1MHz/1Hz) / (2*pi * 1kOhm * 40 pF) = 3.978873577 Mbaud  

[Cable Attenuation](https://www.tonercable.com/wp-content/uploads/2021/07/Cable-Atten.pdf)  
[Insertion Loss](https://rftools.io/calculators/protocol/ethernet-cable/?length=1&speed=1)  
Cat5e:
4 Mbaud:   -0.04051000000 dB/m
10 Mbaud:  -0.06466011546 dB/m
100 Mbaud: -0.2197500000 dB/m

at 100m:
4 Mbaud:   -4.051000000 dB/m
10 Mbaud:  -6.466011546 dB/m
100 Mbaud: -21.97500000 dB/m