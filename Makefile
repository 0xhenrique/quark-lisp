QEMU = qemu-system-i386 -nographic -net none -boot a \
	-drive file=quark.bin,index=0,if=floppy,format=raw,readonly=on

quark.bin: quark.asm
	nasm -f bin -o $@ quark.asm

# ctrl-a x to quit
run: quark.bin
	$(QEMU)

# make test T=eval10
T = lisp
test: quark.bin
	sh test/type.sh test/$(T).lisp | $(QEMU)

clean:
	rm -f quark.bin

.PHONY: run test clean
