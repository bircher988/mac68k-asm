; PrivateA.Asm - names another module keeps to itself: a constant and a label
	XDEF	Start
	XREF	Shared
Start	MOVE.W	#LIMIT,D0
	JSR	Helper
	JSR	Shared
	RTS
	END
