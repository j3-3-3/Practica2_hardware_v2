.text

#        ENTRY                  /*  mark the first instruction to call */
.global start

start:
.arm    /* indicates that we are using the ARM instruction set */

#------standard initial code
# --- Setup interrupt / exception vectors
      B       Reset_Handler
/* In this version we do not use the following handlers */
################################################################################
#-----------Undefined_Handler:
#      B       Undefined_Handler
#----------SWI_Handler:
#      B       SWI_Handler
#----------Prefetch_Handler:
#      B       Prefetch_Handler
#----------Abort_Handler:
#      B       Abort_Handler
#         NOP      /* Reserved vector */
#----------IRQ_Handler:
#      B       IRQ_Handler
#----------FIQ_Handler:
#      B       FIQ_Handler

################################################################################
# Reset Handler:
# the processor starts executing this code after system reset
################################################################################
Reset_Handler:
#
        MOV     sp, #0x4000      /*  set up stack pointer (r13) */
#
#  USING A .C FUNCTION
#
# FUNCTION CALL the parameters are stored in r0 and r1
# If there are 4 or less parameters when calling a C function the compiler
# assumes that they have been stored in r0-r3.
# If there are more parameters you have to store them in the data stack
# using the stack pointer

        //LDR     r0, =cuadricula  /*  puntero a la @ inicial de la cuadricula */
.extern     main
        ldr         r5, =main
        //mov         lr, pc
        //bx          r5

		bl main

stop:
        B       stop        /*  end of program */

################################################################################

.end
#        END


/* -----------------------------------------------------------------------------
     * void candidatos_propagar_arm(CELDA cuadricula[NUM_FILAS][NUM_COLUMNAS],
     *                              uint8_t fila, uint8_t columna)
     *
     * Parámetros (AAPCS):
     *   r0 = base pointer to cuadricula (CELDA*)
     *   r1 = fila   (0..8)
     *   r2 = columna (0..8)
     *
     * Usa: r4..r11 como registros callee-saved; r0..r3 temporales para llamadas.
     * Estructura:  fila -> columna -> region 3x3
     * ---------------------------------------------------------------------------*/

	.global candidatos_propagar_arm
    .type   candidatos_propagar_arm, %function

candidatos_propagar_arm:
    @ Prologo: preservar registros callee-saved y lr
    PUSH    {r4-r11, lr}

    @ Guardamos parámetros locales
    MOV     r4, r1              @ r4 = fila
    MOV     r5, r2              @ r5 = columna
    MOV     r6, r0              @ r6 = base pointer (cuadricula)

    @ -------------------------------------------------------
    @ obtener valor = celda_leer_valor(cuadricula[fila][columna])
    @ direccion_index = (fila*9 + columna) * 2  (hword)
    MOV     r7, #9              @ const 9
    MUL     r8, r4, r7          @ r8 = fila * 9
    ADD     r8, r8, r5          @ r8 = fila*9 + columna
    LSL     r8, r8, #1          @ *2 bytes per CELDA
    ADD     r8, r6, r8          @ r8 = &cuadricula[fila][columna]
    LDRH    r0, [r8]            @ r0 = CELDA value (16-bit)
    BL      celda_leer_valor    @ r0 = valor (uint8_t)
    MOV     r9, r0              @ r9 = valor to propagate

    @ If valor == 0 then nothing to propagate -> early return
    CMP     r9, #0
    BEQ     prop_epilogo_return_void

    @ -------------------------------------------------------
    @ 1) recorrer fila: for (j=0..8) if (j!=col) celda_eliminar_candidato(&cuadricula[fila][j], valor)
    MOV     r10, #0             @ j = 0
fila_loop:
    CMP     r10, #9
    BEQ     fin_fila_loop

    CMP     r10, r5             @ j == columna ?
    BEQ     fila_next

    @ calcular addr &cuadricula[fila][j]
    MUL     r11, r4, r7         @ r11 = fila * 9
    ADD     r11, r11, r10       @ r11 += j
    LSL     r11, r11, #1        @ *2
    ADD     r11, r6, r11        @ r11 = address

    @ llamar a celda_eliminar_candidato(&celda, valor)
    MOV     r0, r11             @ arg1 = pointer
    MOV     r1, r9              @ arg2 = valor
    BL      celda_eliminar_candidato

fila_next:
    ADD     r10, r10, #1
    B       fila_loop
fin_fila_loop:

    @ -------------------------------------------------------
    @ 2) recorrer columna: for (i=0..8) if (i!=fila) celda_eliminar_candidato(&cuadricula[i][columna], valor)
    MOV     r10, #0             @ i = 0
col_loop:
    CMP     r10, #9
    BEQ     fin_col_loop

    CMP     r10, r4             @ i == fila ?
    BEQ     col_next

    MUL     r11, r10, r7        @ r11 = i * 9
    ADD     r11, r11, r5        @ r11 += columna
    LSL     r11, r11, #1
    ADD     r11, r6, r11        @ address

    MOV     r0, r11
    MOV     r1, r9
    BL      celda_eliminar_candidato

col_next:
    ADD     r10, r10, #1
    B       col_loop
fin_col_loop:

    @ -------------------------------------------------------
    @ 3) recorrer region 3x3:
    @    init_region table: {0,0,0,3,3,3,6,6,6}
    @    init_i = init_region[fila]; init_j = init_region[columna];
    @    for (i=init_i; i<init_i+3; i++)
    @      for (j=init_j; j<init_j+3; j++)
    @         if (i!=fila || j!=columna) celda_eliminar_candidato(&cuadricula[i][j], valor)
    LDR     r11, =init_region
    LDRB    r12, [r11, r4]      @ r12 = init_i
    LDRB    r11, [r11, r5]      @ r11 = init_j
    ADD     r2, r12, #3         @ r2 = end_i
    ADD     r3, r11, #3         @ r3 = end_j

    MOV     r6, r12             @ i = init_i
region_i_loop:
    CMP     r6, r2
    BEQ     fin_region

    MOV     r7, r11             @ j = init_j
region_j_loop:
    CMP     r7, r3
    BEQ     region_i_next

    CMP     r6, r4
    BNE     region_do_cell
    CMP     r7, r5
    BEQ     region_skip_cell

region_do_cell:
    MUL     r8, r6, r7, LSL #0  @ compute i*9 below (we'll use r7 for j)
    MUL     r8, r6, r7          @ (placeholder, replaced next lines)
    @ better compute i*9 + j:
    MOV     r8, r6
    MUL     r8, r8, #9          @ r8 = i * 9
    ADD     r8, r8, r7          @ r8 += j
    LSL     r8, r8, #1          @ *2
    ADD     r8, r0, r8          @ addr = base + offset
    MOV     r0, r8
    MOV     r1, r9
    BL      celda_eliminar_candidato

region_skip_cell:
    ADD     r7, r7, #1
    B       region_j_loop

region_i_next:
    ADD     r6, r6, #1
    B       region_i_loop

fin_region:
    @ Epilogo y retorno (void)
prop_epilogo_return_void:
    POP     {r4-r11, pc}       @ restaura y retorna (pc <- lr)
    @ no .ltorg aquí porque depende del archivo
    .ltorg

    /* tabla init_region */
    .align 2
init_region:
    .byte 0,0,0,3,3,3,6,6,6


    /* -------------------------------------------------------------------------
     * candidatos_actualizar_arm
     * int candidatos_actualizar_arm(CELDA cuadricula[9][9])
     *
     * Implementa:
     *  - borrar todos los candidatos (aquí: llamando celda_eliminar_candidato v=1..9 por celda)
     *  - recorrer toda la cuadrícula: si celda tiene valor != 0 -> llamar candidatos_propagar_arm
     *  - contar celdas vacías y devolver el contador en r0
     * ----------------------------------------------------------------------*/

.global candidatos_actualizar_arm
.type   candidatos_actualizar_arm, %function


candidatos_actualizar_arm:
    PUSH    {r4-r11, lr}       @ salvamos frame compatible con compilador

    MOV     r4, r0             @ r4 = base pointer cuadricula
    MOV     r5, #0             @ r5 = i (fila)
    MOV     r6, #0             @ r6 = j (col)
    MOV     r7, #0             @ r7 = v (valor candidato)
    MOV     r8, #0             @ r8 = counter celdas_vacias

    @ ---------- 1) Borrar todos los candidatos: por cada celda, para v=1..9 llamar celda_eliminar_candidato
outer_i_clear:
    CMP     r5, #9
    BEQ     clear_done
    MOV     r6, #0             @ j = 0
inner_j_clear:
    CMP     r6, #9
    BEQ     inner_clear_next_i

    @ calcular addr = &cuadricula[i][j]
    MUL     r9, r5, #9         @ r9 = i*9
    ADD     r9, r9, r6
    LSL     r9, r9, #1         @ *2
    ADD     r9, r4, r9         @ r9 = address of cell

    @ Para v = 1..9, llamar a celda_eliminar_candidato(&cell, v)
    MOV     r7, #1
clear_v_loop:
    CMP     r7, #10            @ while v <= 9
    BEQ     clear_v_next_cell

    MOV     r0, r9             @ arg1 = &cell
    MOV     r1, r7             @ arg2 = v
    BL      celda_eliminar_candidato

    ADD     r7, r7, #1
    B       clear_v_loop

clear_v_next_cell:
    ADD     r6, r6, #1
    B       inner_j_clear

inner_clear_next_i:
    ADD     r5, r5, #1
    B       outer_i_clear

clear_done:

    @ ---------- 2) Recalcular candidatos: para cada celda con valor!=0 llamar candidatos_propagar_arm; contar vacías
    MOV     r5, #0             @ i = 0
recalc_outer_i:
    CMP     r5, #9
    BEQ recalc_done
    MOV     r6, #0             @ j = 0
recalc_inner_j:
    CMP     r6, #9
    BEQ recalc_next_i

    @ addr = &cuadricula[i][j]
    MUL     r9, r5, #9
    ADD     r9, r9, r6
    LSL     r9, r9, #1
    ADD     r9, r4, r9

    LDRH    r0, [r9]           @ r0 = CELDA (raw 16-bit)
    BL      celda_leer_valor   @ r0 = valor
    CMP     r0, #0
    BEQ     recalc_cell_empty

    @ si valor != 0 -> llamar a candidatos_propagar_arm(base, i, j)
    MOV     r0, r4             @ arg0 = base cuadricula
    MOV     r1, r5             @ arg1 = i
    MOV     r2, r6             @ arg2 = j
    BL      candidatos_propagar_arm
    B       recalc_next_col

recalc_cell_empty:
    ADD     r8, r8, #1         @ celdas_vacias++

recalc_next_col:
    ADD     r6, r6, #1
    B       recalc_inner_j

recalc_next_i:
    ADD     r5, r5, #1
    B       recalc_outer_i

recalc_done:
    @ r8 contiene numero de celdas vacías -> devolver en r0
    MOV     r0, r8

    POP     {r4-r11, pc}      @ restaurar y return (pc <- lr)
    .ltorg
