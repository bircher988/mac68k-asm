; PrivateC.Asm - uses only what PrivateB exports
	XDEF	Start
	XREF	Shared
Start	JSR	Shared
	RTS
	END
