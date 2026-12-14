---
name: Hardware validation record
about: Record one physical test of the app with a real tool (see docs/HARDWARE_TESTING.md)
title: "hardware: "
labels: hardware
---

<!-- One record per test session. Keep raw captures and device addresses local.
     "Not performed" is a valid answer; an invented result is not. -->

## App version and commit

## Phone, Android version and tool model

## Reference level selected on the tool
<!-- Front, rear, tripod or other, or not recorded -->

## Permanent Laser
<!-- On, off, or both tested -->

## Tool display versus app, per reading
<!-- Distance and unit on the tool, distance and unit in the app, offset applied, saved result.
     Example: 1) tool 1.456 m, app 1.456 m, no offset, saved once -->
1.

## Checks performed (tick only what you did)
- [ ] Physical button on the tool saved exactly one reading
- [ ] Capture button in the app saved exactly one reading
- [ ] Reconnect, then one more reading
- [ ] Restart the app, history still present
- [ ] Negative clearance showed a warning
- [ ] Report or print output matched the saved readings

## Anything unexpected
