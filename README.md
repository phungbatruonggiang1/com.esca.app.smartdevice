# ESCA Smart Device

The IoT devices of the DX-U2100 (design board 7), through esca-iotd's
common model for every source: Modbus, I2C, BLE, CAN, digital I/O, MQTT in
the LAN.

| Tab | Shows |
|---|---|
| Devices | Every device with its main value and connection, live (Iot1 `PropertyChanged`, `DeviceStateChanged`); a device's values, 24 h history, linked rules; adding one (`AddDevice`) by connection and profile; removing one |
| Control | Switches of the devices that have a `set on` command; each asks first and goes through Iot1 `Command`, which esca-guardd checks; a refusal is shown in the guard's words; sending a CAN message (Bus1 `CanSend`) |
| Rules | esca-iotd's rules (`ListRules`, `SetRule`, `EnableRule`, `RemoveRule`): if a value crosses a limit (for some time), switch a device |
| Activity | Commands from here, rules fired, devices going offline, and commands the guard refused (Log1, kind `deny`) |
| Ports | The hardware ports of esca-busd (`ListPorts`) |

Rules run in esca-iotd, on the board, with or without this application.
The editor's form of each rule, the activity and a per-minute log of values
(for the history) are kept in `$XDG_DATA_HOME/esca/smartdevice/`.

## Building and testing on the development host

    flutter pub get
    flutter analyze
    flutter test

`test_screenshots/` renders every tab in both themes.
