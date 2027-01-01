; PrivateB.Asm - LIMIT and Helper are its own; only Shared is exported
LIMIT	EQU	256
	XDEF	Shared
Shared	MOVE.W	#LIMIT,D1
Helper	NOP
	RTS
	END
