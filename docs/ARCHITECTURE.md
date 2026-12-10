# Architecture

`main.dart` coordinates BLE discovery, connection and measurement events. `bosch_protocol.dart` checks frame structure and decodes length. `measurement_history.dart` stores readings. Inspection setup, capture, unit conversion and reporting live in the `inspection_*` modules. Android platform channels open the document picker and print preview.

The current record represents a distance in metres. Area, volume and angle support will require explicit quantity types, compatible units and a storage migration.
