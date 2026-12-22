#!/bin/sh
# types a file into qemu. slowly: the bios looks at the serial port 18 times a second and only has room for 15 keys
sleep 2
tr '\n' '\r' < "$1" | while k=$(dd bs=12 count=1 2>/dev/null; echo .); [ "$k" != . ]; do
    printf %s "${k%.}"
    sleep .08
done
sleep 1
printf '\001x'      # ctrl-a x
