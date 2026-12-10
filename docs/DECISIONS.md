# Engineering decisions

Store raw distance separately from offsets and corrections so historical captures remain traceable. Snapshot assigned inspection readings so history edits cannot silently alter a report. Limit Bluetooth decoding to observed frames. Keep a single Flutter application and use Android platform channels for document exchange and printing.
