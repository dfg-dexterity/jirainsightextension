*&---------------------------------------------------------------------*
*& Report ZTRM_CONFIG_EXPLORER
*&---------------------------------------------------------------------*
*& Explorador da configuração do SAP TRM (Tesouraria).
*&
*& Mostra o caminho da configuração em ALV, com exportação para Excel
*& (função standard do ALV) e drill-down entre os níveis:
*&
*&   produto -> transação -> movimento -> atribuição (movimento +
*&   direção) -> tipo de atualização -> esquema contábil -> símbolos
*&   -> conta do Razão, mais a posição (procedimento, avaliação,
*&   delimitação) e a derivação da referência contábil (TPM32).
*&
*& Como usar:
*&   - Lista inicial: clique na DESCRIÇÃO de uma etapa para abrir a
*&     tabela de configuração; clique na TRANSAÇÃO para ir ao
*&     customizing.
*&   - Dentro de uma tabela: duplo clique numa linha desce para a
*&     etapa seguinte, já filtrada pela linha escolhida.
*&   - Modo "Relação por tipo de produto": uma linha por produto,
*&     transação, condição, movimento, direção e esquema contábil, com
*&     as contas a débito e a crédito e a situação de cada linha.
*&   - Modo "Ficha do tipo de produto": informe o tipo de produto e o
*&     programa percorre as ligações e mostra numa lista só tudo o que
*&     está ligado a ele; o que não foi alcançado aparece no fim.
*&   - Etapa "Localizador de tabelas": lista as tabelas de customizing
*&     do TRM existentes no sistema; duplo clique abre o conteúdo.
*&
*& IMPORTANTE: os nomes de tabela do catálogo (método BUILD_CATALOG)
*& são candidatos e precisam ser conferidos em cada sistema. O
*& programa verifica em tempo de execução se a tabela existe; etapa
*& sem tabela aparece como "Tabela a identificar" e aceita o nome
*& digitado na hora. Requer ABAP 7.40 ou superior. Somente leitura.
*&---------------------------------------------------------------------*
REPORT ztrm_config_explorer.

CONSTANTS gc_txtcol TYPE fieldname VALUE 'ZZ_DESCRICAO'.
* Logo do cabeçalho: nome do objeto carregado na transação OAER
* (classe PICTURES, tipo OT). Sem o objeto, o cabeçalho sai sem logo.
CONSTANTS gc_logo TYPE c LENGTH 30 VALUE 'ZDEXTERITY_LOGO'.

TYPES: BEGIN OF ty_node,
         etapa    TYPE c LENGTH 4,
         faixa    TYPE c LENGTH 22,
         descr    TYPE c LENGTH 60,
         tabname  TYPE tabname,
         linhas   TYPE i,
         status   TYPE c LENGTH 30,
         tcode    TYPE sy-tcode,
         nota     TYPE c LENGTH 120,
         id       TYPE c LENGTH 4,
         txttab   TYPE tabname,
         cands    TYPE c LENGTH 120,
         txtcands TYPE c LENGTH 120,
       END OF ty_node,
       ty_nodes TYPE STANDARD TABLE OF ty_node WITH DEFAULT KEY.

TYPES: BEGIN OF ty_link,
         de     TYPE c LENGTH 4,
         para   TYPE c LENGTH 4,
         campos TYPE c LENGTH 120,
       END OF ty_link,
       ty_links TYPE STANDARD TABLE OF ty_link WITH DEFAULT KEY.

TYPES: BEGIN OF ty_find,
         tabname TYPE tabname,
         ddtext  TYPE as4text,
         linhas  TYPE i,
       END OF ty_find,
       ty_finds TYPE STANDARD TABLE OF ty_find WITH DEFAULT KEY.

TYPES: BEGIN OF ty_ficha,
         nivel   TYPE i,
         etapa   TYPE c LENGTH 80,
         tabname TYPE tabname,
         chave   TYPE c LENGTH 120,
         descr   TYPE c LENGTH 80,
         dados   TYPE c LENGTH 255,
         node    TYPE c LENGTH 4,
       END OF ty_ficha,
       ty_fichas TYPE STANDARD TABLE OF ty_ficha WITH DEFAULT KEY.

TYPES: BEGIN OF ty_rel,
         gsart        TYPE tzpa-gsart,
         gsart_txt    TYPE tzpat-ltx,
         sanlf        TYPE tzpa-sanlf,
         sfhaart      TYPE at10-sfhaart,
         sfhaart_txt  TYPE at10t-xtext,
         skoart       TYPE c LENGTH 4,
         skoart_txt   TYPE tzk0a-xkoartl,
         sbewart      TYPE tzb0a-sbewart,
         sbewart_txt  TYPE tzb0t-xbewart,
         origem       TYPE c LENGTH 40,
         direcao      TYPE c LENGTH 1,
         dft          TYPE trdc_dflowtype-dis_flowtype,
         dft_txt      TYPE trdc_dflowtype_t-dis_flowtypetext,
         szart        TYPE trac_dftrule1-szart,
         postrule     TYPE trac_postrule-posting_rule,
         postrule_txt TYPE trac_postrule_t-post_rule_text,
         blart        TYPE trac_postrule-document_type,
         d_key        TYPE trac_postrule-d_posting_key,
         d_sym        TYPE trac_postrule-d_acc_symbol,
         d_sym_txt    TYPE trac_accsymb_t-acc_symbol_text,
         d_contas     TYPE c LENGTH 255,
         c_key        TYPE trac_postrule-c_posting_key,
         c_sym        TYPE trac_postrule-c_acc_symbol,
         c_sym_txt    TYPE trac_accsymb_t-acc_symbol_text,
         c_contas     TYPE c LENGTH 255,
         situacao     TYPE c LENGTH 50,
       END OF ty_rel,
       ty_rels TYPE STANDARD TABLE OF ty_rel WITH DEFAULT KEY.

TYPES: BEGIN OF ty_f4,
         code TYPE char10,
         text TYPE text60,
       END OF ty_f4,
       ty_f4s TYPE STANDARD TABLE OF ty_f4 WITH DEFAULT KEY.

DATA: gv_bad TYPE string,
      gv_msg TYPE string.

DATA: gv_gsart TYPE c LENGTH 3,
      gv_bukrs TYPE c LENGTH 4,
      gv_varea TYPE c LENGTH 3.

* gv_tit1 é declarado implicitamente pelo TITLE do bloco abaixo
SELECTION-SCREEN BEGIN OF BLOCK b1 WITH FRAME TITLE gv_tit1.
SELECT-OPTIONS: s_gsart FOR gv_gsart,
                s_bukrs FOR gv_bukrs,
                s_varea FOR gv_varea.
PARAMETERS: p_spras TYPE sy-langu DEFAULT sy-langu OBLIGATORY,
            p_max   TYPE i DEFAULT 5000.
SELECTION-SCREEN END OF BLOCK b1.

SELECTION-SCREEN BEGIN OF BLOCK b2 WITH FRAME TITLE gv_tit2.
PARAMETERS: p_relac RADIOBUTTON GROUP modo DEFAULT 'X',
            p_etapa RADIOBUTTON GROUP modo,
            p_ficha RADIOBUTTON GROUP modo.
SELECTION-SCREEN END OF BLOCK b2.

* Tabelas ainda não confirmadas no dicionário: informar o nome técnico.
* Os campos são localizados pelo elemento de dados.
SELECTION-SCREEN BEGIN OF BLOCK b3 WITH FRAME TITLE gv_tit3.
PARAMETERS: p_tmovt TYPE tabname DEFAULT 'AT12',
            p_tcont TYPE tabname DEFAULT 'AT11',
            p_tassg TYPE tabname.
SELECTION-SCREEN END OF BLOCK b3.

*----------------------------------------------------------------------*
CLASS lcl_view DEFINITION DEFERRED.

CLASS lcl_app DEFINITION.
  PUBLIC SECTION.
    CLASS-DATA: gt_nodes TYPE ty_nodes,
                gt_links TYPE ty_links.
    CLASS-METHODS:
      run,
      open_node    IMPORTING iv_index TYPE i
                   RETURNING VALUE(rv_changed) TYPE abap_bool,
      call_tcode   IMPORTING iv_tcode TYPE sy-tcode,
      show_table   IMPORTING iv_tab    TYPE tabname
                             iv_txttab TYPE tabname OPTIONAL
                             iv_descr  TYPE csequence OPTIONAL
                             iv_node   TYPE csequence OPTIONAL
                             iv_where  TYPE string OPTIONAL,
      drill        IMPORTING iv_node TYPE csequence
                             is_row  TYPE any,
      table_exists IMPORTING iv_tab TYPE csequence
                   RETURNING VALUE(rv_ok) TYPE abap_bool,
      get_fields   IMPORTING iv_tab TYPE tabname
                   RETURNING VALUE(rt_fields) TYPE ddfields,
      f4_show      IMPORTING iv_kind     TYPE csequence
                             iv_dynfield TYPE csequence,
      check_range  IMPORTING iv_kind  TYPE csequence
                             it_range TYPE STANDARD TABLE
                   RETURNING VALUE(rv_bad) TYPE string.
  PRIVATE SECTION.
    CLASS-METHODS:
      build_catalog,
      add_node     IMPORTING iv_id    TYPE csequence
                             iv_etapa TYPE csequence
                             iv_faixa TYPE csequence
                             iv_descr TYPE csequence
                             iv_cands TYPE csequence OPTIONAL
                             iv_txt   TYPE csequence OPTIONAL
                             iv_tcode TYPE csequence OPTIONAL
                             iv_nota  TYPE csequence OPTIONAL,
      add_link     IMPORTING iv_de     TYPE csequence
                             iv_para   TYPE csequence
                             iv_campos TYPE csequence,
      resolve,
      first_existing IMPORTING iv_cands TYPE csequence
                     RETURNING VALUE(rv_tab) TYPE tabname,
      authorized   IMPORTING iv_tab TYPE csequence
                   RETURNING VALUE(rv_ok) TYPE abap_bool,
      count_rows   IMPORTING iv_tab TYPE csequence
                   RETURNING VALUE(rv_cnt) TYPE i,
      has_field    IMPORTING iv_tab   TYPE csequence
                             iv_field TYPE csequence
                   RETURNING VALUE(rv_ok) TYPE abap_bool,
      pick_field   IMPORTING iv_tab      TYPE csequence
                             iv_synonyms TYPE csequence
                   RETURNING VALUE(rv_field) TYPE fieldname,
      read_table   IMPORTING iv_tab    TYPE tabname
                             iv_txttab TYPE tabname
                             iv_where  TYPE string
                             iv_nofilter TYPE abap_bool DEFAULT abap_false
                   EXPORTING er_data   TYPE REF TO data,
      f4_values    IMPORTING iv_kind TYPE csequence
                   RETURNING VALUE(rt_values) TYPE ty_f4s,
      fill_texts   IMPORTING iv_txttab TYPE tabname
                   CHANGING  ct_data   TYPE STANDARD TABLE,
      ask_table    RETURNING VALUE(rv_tab) TYPE tabname,
      show_finder,
      show_ficha,
      walk         IMPORTING iv_node    TYPE csequence
                             is_row     TYPE any
                             iv_level   TYPE i
                   CHANGING  ct_ficha   TYPE ty_fichas
                             ct_skipped TYPE ty_nodes,
      add_ficha_rows IMPORTING is_node  TYPE ty_node
                               iv_where TYPE string
                               iv_level TYPE i
                     CHANGING  ct_ficha   TYPE ty_fichas
                               ct_skipped TYPE ty_nodes,
      link_where   IMPORTING is_link      TYPE ty_link
                             iv_child_tab TYPE tabname
                             is_row       TYPE any
                   RETURNING VALUE(rv_where) TYPE string.
ENDCLASS.

CLASS lcl_view DEFINITION.
  PUBLIC SECTION.
    DATA: mr_data  TYPE REF TO data,
          mv_kind  TYPE c LENGTH 1,      " N = etapas, T = tabela, F = localizador, P = ficha, R = relação
          mv_node  TYPE c LENGTH 4,
          mv_title TYPE lvc_title,
          mo_salv  TYPE REF TO cl_salv_table.
    METHODS:
      display,
      on_double_click FOR EVENT double_click OF cl_salv_events_table
        IMPORTING row column,
      on_link_click FOR EVENT link_click OF cl_salv_events_table
        IMPORTING row column.
  PRIVATE SECTION.
    METHODS set_col IMPORTING iv_name    TYPE csequence
                              iv_text    TYPE csequence
                              iv_hotspot TYPE abap_bool DEFAULT abap_false
                              iv_hide    TYPE abap_bool DEFAULT abap_false.
ENDCLASS.

*----------------------------------------------------------------------*
* Relação por tipo de produto: uma linha por produto, transação,
* condição, movimento, direção e esquema contábil, até as contas.
CLASS lcl_rel DEFINITION.
  PUBLIC SECTION.
    CLASS-METHODS run.
  PRIVATE SECTION.
    TYPES: BEGIN OF ty_gen,
             gsart   TYPE c LENGTH 10,
             sfhaart TYPE c LENGTH 10,
             rantyp  TYPE c LENGTH 2,
             sbewart TYPE c LENGTH 10,
             skoart  TYPE c LENGTH 10,
             direc   TYPE c LENGTH 2,
             dft     TYPE c LENGTH 20,
           END OF ty_gen,
           ty_gens TYPE STANDARD TABLE OF ty_gen WITH DEFAULT KEY.
    CLASS-DATA: gt_movt  TYPE ty_gens,
                gt_cont  TYPE ty_gens,
                gt_assg  TYPE ty_gens,
                gt_tzpat TYPE STANDARD TABLE OF tzpat,
                gt_at10t TYPE STANDARD TABLE OF at10t,
                gt_tzb0t TYPE STANDARD TABLE OF tzb0t,
                gt_tzk01 TYPE STANDARD TABLE OF tzk01,
                gt_tzk0a TYPE STANDARD TABLE OF tzk0a,
                gt_dftt  TYPE STANDARD TABLE OF trdc_dflowtype_t,
                gt_rule  TYPE STANDARD TABLE OF trac_dftrule1,
                gt_post  TYPE STANDARD TABLE OF trac_postrule,
                gt_postt TYPE STANDARD TABLE OF trac_postrule_t,
                gt_symt  TYPE STANDARD TABLE OF trac_accsymb_t,
                gt_rep   TYPE STANDARD TABLE OF tracc_accsymbrep,
                gt_rel   TYPE ty_rels,
                gv_noassg TYPE abap_bool.
    CLASS-METHODS:
      load_generic IMPORTING iv_tab  TYPE tabname
                             iv_need TYPE csequence
                   EXPORTING et_data TYPE ty_gens
                             ev_ok   TYPE abap_bool,
      find_field   IMPORTING it_fields TYPE ddfields
                             iv_names  TYPE csequence
                             iv_rolls  TYPE csequence
                   RETURNING VALUE(rv_field) TYPE fieldname,
      val          IMPORTING is_row   TYPE any
                             iv_field TYPE fieldname
                   RETURNING VALUE(rv_val) TYPE string,
      emit_pair    IMPORTING is_row    TYPE ty_rel
                             iv_rantyp TYPE tzpa-rantyp
                             iv_prefix TYPE string
                             iv_own    TYPE abap_bool,
      emit_dft     IMPORTING is_row    TYPE ty_rel
                             iv_prefix TYPE string
                             iv_own    TYPE abap_bool,
      accounts     IMPORTING iv_symbol TYPE csequence
                             iv_prefix TYPE string
                   RETURNING VALUE(rv_list) TYPE string,
      has_own      IMPORTING iv_prefix TYPE string
                   RETURNING VALUE(rv_ok) TYPE abap_bool.
ENDCLASS.

*----------------------------------------------------------------------*
CLASS lcl_app IMPLEMENTATION.

  METHOD run.
    DATA lo_view TYPE REF TO lcl_view.
    build_catalog( ).
    resolve( ).
    IF p_ficha = abap_true.
      show_ficha( ).
      RETURN.
    ENDIF.
    CREATE OBJECT lo_view.
    GET REFERENCE OF gt_nodes INTO lo_view->mr_data.
    lo_view->mv_kind  = 'N'.
    lo_view->mv_title = 'Caminho da configuração do TRM'.
    lo_view->display( ).
  ENDMETHOD.

  METHOD build_catalog.
*   Candidatos de tabela separados por vírgula: vale o primeiro que
*   existir no sistema. CONFERIR em cada cliente (SE11).
    CLEAR: gt_nodes, gt_links.

*   --- Operacional -------------------------------------------------
    add_node( iv_id = 'PROD' iv_etapa = '1.1' iv_faixa = 'Operacional'
              iv_descr = 'Tipos de produto'
              iv_cands = 'TZPA' iv_txt = 'TZPAT' ).
    add_node( iv_id = 'TRAN' iv_etapa = '1.2' iv_faixa = 'Operacional'
              iv_descr = 'Tipos de transação por produto'
              iv_cands = 'AT10' iv_txt = 'AT10T' ).
    add_node( iv_id = 'MOVT' iv_etapa = '1.3' iv_faixa = 'Operacional'
              iv_descr = 'Tipos de movimento por tipo de transação'
              iv_nota  = 'Informar a tabela (campo da tela de seleção)' ).
    add_node( iv_id = 'MOVI' iv_etapa = '1.4' iv_faixa = 'Operacional'
              iv_descr = 'Tipos de movimento (definição)'
              iv_cands = 'TZB0A' iv_txt = 'TZB0T' ).
    add_node( iv_id = 'CONT' iv_etapa = '1.5' iv_faixa = 'Operacional'
              iv_descr = 'Tipos de condição por tipo de transação'
              iv_nota  = 'Informar a tabela (campo da tela de seleção)' ).
    add_node( iv_id = 'COND' iv_etapa = '1.6' iv_faixa = 'Operacional'
              iv_descr = 'Tipos de condição (definição)'
              iv_cands = 'TZK01' iv_txt = 'TZK0A' ).

*   --- Tipo de atualização ------------------------------------------
    add_node( iv_id = 'ASSG' iv_etapa = '2.1' iv_faixa = 'Atualização'
              iv_descr = 'Atribuição movimento + direção -> tipo de atualização'
              iv_nota  = 'Localizar a tabela (padrões TRDC*, TRLC*, TRTM*)' ).
    add_node( iv_id = 'UPDT' iv_etapa = '2.2' iv_faixa = 'Atualização'
              iv_descr = 'Tipos de atualização'
              iv_cands = 'TRDC_DFLOWTYPE' iv_txt = 'TRDC_DFLOWTYPE_T' ).
    add_node( iv_id = 'UPDC' iv_etapa = '2.3' iv_faixa = 'Atualização'
              iv_descr = 'Categorias (utilizações) dos tipos de atualização'
              iv_nota  = 'Delimitação, avaliação, transações derivadas: localizar a tabela (TRDC*)' ).

*   --- Posição ------------------------------------------------------
    add_node( iv_id = 'VARE' iv_etapa = '3.1' iv_faixa = 'Posição'
              iv_descr = 'Áreas de avaliação'
              iv_cands = 'TRGC_VAL_AREA' ).
    add_node( iv_id = 'ACCD' iv_etapa = '3.2' iv_faixa = 'Posição'
              iv_descr = 'Códigos contábeis'
              iv_cands = 'TRGC_TR_ACC_CODE' ).
    add_node( iv_id = 'PMPR' iv_etapa = '3.3' iv_faixa = 'Posição'
              iv_descr = 'Procedimentos de administração de posição'
              iv_cands = 'TRGC_PM_PROC'
              iv_nota  = 'Avaliação e delimitação ficam dentro do procedimento' ).
    add_node( iv_id = 'PMPD' iv_etapa = '3.4' iv_faixa = 'Posição'
              iv_descr = 'Derivação do procedimento de adm. de posição'
              iv_nota  = 'Regra de derivação: localizar a tabela (TRGC*, TKEDR*)' ).

*   --- Contábil -----------------------------------------------------
    add_node( iv_id = 'ADAS' iv_etapa = '4.1' iv_faixa = 'Contábil'
              iv_descr = 'Atribuição tipo de atualização -> esquema contábil'
              iv_cands = 'TRAC_DFTRULE1' ).
    add_node( iv_id = 'ADPS' iv_etapa = '4.2' iv_faixa = 'Contábil'
              iv_descr = 'Esquemas contábeis (especificações de lançamento)'
              iv_cands = 'TRAC_POSTRULE' iv_txt = 'TRAC_POSTRULE_T' ).
    add_node( iv_id = 'ADSY' iv_etapa = '4.3' iv_faixa = 'Contábil'
              iv_descr = 'Símbolos de conta'
              iv_cands = 'TRAC_ACCSYMB' iv_txt = 'TRAC_ACCSYMB_T' ).
    add_node( iv_id = 'ADGL' iv_etapa = '4.4' iv_faixa = 'Contábil'
              iv_descr = 'Símbolo + referência -> conta do Razão'
              iv_cands = 'TRACC_ACCSYMBREP' ).
    add_node( iv_id = 'AARE' iv_etapa = '4.5' iv_faixa = 'Contábil'
              iv_descr = 'Referências de classificação contábil'
              iv_cands = 'TRACC_AA_REF' iv_txt = 'TRACC_AA_REF_T' ).
    add_node( iv_id = 'AARD' iv_etapa = '4.6' iv_faixa = 'Contábil'
              iv_descr = 'Derivação da referência de classificação contábil'
              iv_tcode = 'TPM32'
              iv_nota  = 'Regra de derivação: clique na transação para abrir' ).

*   --- Ferramentas --------------------------------------------------
    add_node( iv_id = 'FIND' iv_etapa = '9.1' iv_faixa = 'Ferramentas'
              iv_descr = 'Localizador de tabelas de customizing do TRM'
              iv_nota  = 'Lista as tabelas existentes neste sistema, com descrição' ).

*   Ligações do drill-down. Cada item é uma lista de nomes possíveis
*   do mesmo campo (separados por /); usa o primeiro que existir em
*   cada lado. Itens são separados por vírgula.
    add_link( iv_de = 'PROD' iv_para = 'TRAN'
              iv_campos = 'GSART/SGSART' ).
    add_link( iv_de = 'TRAN' iv_para = 'MOVT'
              iv_campos = 'GSART/SGSART,SFHAART' ).
    add_link( iv_de = 'TRAN' iv_para = 'CONT'
              iv_campos = 'GSART/SGSART,SFHAART' ).
    add_link( iv_de = 'MOVT' iv_para = 'MOVI'
              iv_campos = 'SFHAZBA/SBEWART' ).
    add_link( iv_de = 'MOVT' iv_para = 'ASSG'
              iv_campos = 'SFHAZBA/SBEWART/FLOWTYPE' ).
    add_link( iv_de = 'CONT' iv_para = 'COND'
              iv_campos = 'SKOART' ).
    add_link( iv_de = 'ASSG' iv_para = 'UPDT'
              iv_campos = 'DIS_FLOWTYPE' ).
    add_link( iv_de = 'UPDT' iv_para = 'UPDC'
              iv_campos = 'DIS_FLOWTYPE' ).
    add_link( iv_de = 'UPDT' iv_para = 'ADAS'
              iv_campos = 'DIS_FLOWTYPE' ).
    add_link( iv_de = 'ADAS' iv_para = 'ADPS'
              iv_campos = 'POSTING_RULE/POST_RULE/POSTRULE/POSTING_SPEC/POSTSPEC' ).
    add_link( iv_de = 'ADPS' iv_para = 'ADSY'
              iv_campos = 'ACC_SYMBOL/ACCSYMB/ACCSYMBOL/SYMBOL' ).
    add_link( iv_de = 'ADSY' iv_para = 'ADGL'
              iv_campos = 'ACC_SYMBOL/ACCSYMB/ACCSYMBOL/SYMBOL' ).
    add_link( iv_de = 'AARE' iv_para = 'ADGL'
              iv_campos = 'AA_REF/ACC_ASS_REF' ).
    add_link( iv_de = 'VARE' iv_para = 'PMPD'
              iv_campos = 'VALUATION_AREA' ).
  ENDMETHOD.

  METHOD add_node.
    DATA ls_node TYPE ty_node.
    ls_node-id       = iv_id.
    ls_node-etapa    = iv_etapa.
    ls_node-faixa    = iv_faixa.
    ls_node-descr    = iv_descr.
    ls_node-cands    = iv_cands.
    ls_node-txtcands = iv_txt.
    ls_node-tcode    = iv_tcode.
    ls_node-nota     = iv_nota.
    APPEND ls_node TO gt_nodes.
  ENDMETHOD.

  METHOD add_link.
    DATA ls_link TYPE ty_link.
    ls_link-de     = iv_de.
    ls_link-para   = iv_para.
    ls_link-campos = iv_campos.
    APPEND ls_link TO gt_links.
  ENDMETHOD.

  METHOD resolve.
    FIELD-SYMBOLS <ls_node> TYPE ty_node.
    LOOP AT gt_nodes ASSIGNING <ls_node>.
      IF <ls_node>-id = 'FIND'.
        <ls_node>-status = 'Ferramenta'.
        CONTINUE.
      ENDIF.
      <ls_node>-tabname = first_existing( <ls_node>-cands ).
      <ls_node>-txttab  = first_existing( <ls_node>-txtcands ).
      IF <ls_node>-tabname IS INITIAL.
        IF <ls_node>-tcode IS NOT INITIAL.
          <ls_node>-status = 'Ver pela transação'.
        ELSE.
          <ls_node>-status = 'Tabela a identificar'.
        ENDIF.
      ELSE.
        <ls_node>-linhas = count_rows( <ls_node>-tabname ).
        <ls_node>-status = 'OK'.
      ENDIF.
    ENDLOOP.
  ENDMETHOD.

  METHOD first_existing.
    DATA: lt_cands TYPE STANDARD TABLE OF string,
          lv_cand  TYPE string.
    SPLIT iv_cands AT ',' INTO TABLE lt_cands.
    LOOP AT lt_cands INTO lv_cand.
      CONDENSE lv_cand NO-GAPS.
      IF lv_cand IS NOT INITIAL AND table_exists( lv_cand ) = abap_true.
        rv_tab = lv_cand.
        RETURN.
      ENDIF.
    ENDLOOP.
  ENDMETHOD.

  METHOD table_exists.
    DATA: lv_tab   TYPE tabname,
          lv_found TYPE tabname.
    lv_tab = iv_tab.
    TRANSLATE lv_tab TO UPPER CASE.
    SELECT SINGLE tabname FROM dd02l INTO lv_found
      WHERE tabname  = lv_tab
        AND as4local = 'A'
        AND tabclass IN ('TRANSP', 'POOL', 'CLUSTER', 'VIEW').
    IF sy-subrc = 0.
      rv_ok = abap_true.
    ENDIF.
  ENDMETHOD.

  METHOD authorized.
    DATA lv_view TYPE dd02v-tabname.
    lv_view = iv_tab.
    CALL FUNCTION 'VIEW_AUTHORITY_CHECK'
      EXPORTING
        view_action                    = 'S'
        view_name                      = lv_view
        no_warning_for_clientindep     = 'X'
      EXCEPTIONS
        invalid_action                 = 1
        no_authority                   = 2
        no_clientindependent_authority = 3
        table_not_found                = 4
        no_linedependent_authority     = 5
        OTHERS                         = 6.
    IF sy-subrc = 2 OR sy-subrc = 3.
      rv_ok = abap_false.
    ELSE.
      rv_ok = abap_true.
    ENDIF.
  ENDMETHOD.

  METHOD count_rows.
    DATA lv_tab TYPE tabname.
    lv_tab = iv_tab.
    TRY.
        SELECT COUNT(*) FROM (lv_tab) INTO rv_cnt.
      CATCH cx_sy_dynamic_osql_error cx_sy_open_sql_db.
        rv_cnt = 0.
    ENDTRY.
  ENDMETHOD.

  METHOD has_field.
    DATA: lo_type   TYPE REF TO cl_abap_typedescr,
          lo_struct TYPE REF TO cl_abap_structdescr,
          lv_field  TYPE string.
    lv_field = iv_field.
    cl_abap_typedescr=>describe_by_name(
      EXPORTING  p_name      = iv_tab
      RECEIVING  p_descr_ref = lo_type
      EXCEPTIONS OTHERS      = 1 ).
    IF sy-subrc <> 0 OR lo_type IS INITIAL.
      RETURN.
    ENDIF.
    TRY.
        lo_struct ?= lo_type.
      CATCH cx_sy_move_cast_error.
        RETURN.
    ENDTRY.
    READ TABLE lo_struct->components TRANSPORTING NO FIELDS
      WITH KEY name = lv_field.
    IF sy-subrc = 0.
      rv_ok = abap_true.
    ENDIF.
  ENDMETHOD.

  METHOD pick_field.
    DATA: lt_syn TYPE STANDARD TABLE OF string,
          lv_syn TYPE string.
    SPLIT iv_synonyms AT '/' INTO TABLE lt_syn.
    LOOP AT lt_syn INTO lv_syn.
      CONDENSE lv_syn NO-GAPS.
      IF lv_syn IS NOT INITIAL AND has_field( iv_tab = iv_tab iv_field = lv_syn ) = abap_true.
        rv_field = lv_syn.
        RETURN.
      ENDIF.
    ENDLOOP.
  ENDMETHOD.

  METHOD read_table.
    DATA: lo_struct TYPE REF TO cl_abap_structdescr,
          lo_new    TYPE REF TO cl_abap_structdescr,
          lo_tab    TYPE REF TO cl_abap_tabledescr,
          lt_comp   TYPE cl_abap_structdescr=>component_table,
          ls_comp   LIKE LINE OF lt_comp,
          lv_where  TYPE string,
          lv_field  TYPE fieldname,
          lv_max    TYPE i,
          lx_root   TYPE REF TO cx_root,
          lv_msg    TYPE string.
*   Cópias locais dos filtros da tela: são referenciadas pelo nome
*   dentro do WHERE dinâmico.
    DATA: lr_gsart LIKE RANGE OF gv_gsart,
          lr_bukrs LIKE RANGE OF gv_bukrs,
          lr_varea LIKE RANGE OF gv_varea.
    FIELD-SYMBOLS <lt_data> TYPE STANDARD TABLE.

    lr_gsart = s_gsart[].
    lr_bukrs = s_bukrs[].
    lr_varea = s_varea[].
    lv_max   = p_max.
    IF iv_nofilter = abap_true.
      CLEAR: lr_gsart, lr_bukrs, lr_varea.
    ENDIF.

*   Tabela de saída = campos da tabela + coluna de descrição
    TRY.
        lo_struct ?= cl_abap_typedescr=>describe_by_name( iv_tab ).
        lt_comp = lo_struct->get_components( ).
        ls_comp-name = gc_txtcol.
        ls_comp-type = cl_abap_elemdescr=>get_c( 80 ).
        APPEND ls_comp TO lt_comp.
        lo_new = cl_abap_structdescr=>create( lt_comp ).
        lo_tab = cl_abap_tabledescr=>create( lo_new ).
        CREATE DATA er_data TYPE HANDLE lo_tab.
      CATCH cx_root.
        CREATE DATA er_data TYPE STANDARD TABLE OF (iv_tab).
    ENDTRY.
    ASSIGN er_data->* TO <lt_data>.

*   Filtros da tela, só quando a tabela tem o campo
    lv_where = iv_where.
    IF lr_gsart IS NOT INITIAL.
      lv_field = pick_field( iv_tab = iv_tab iv_synonyms = 'GSART/SGSART/PRODUCT_TYPE' ).
      IF lv_field IS NOT INITIAL.
        IF lv_where IS NOT INITIAL.
          lv_where = lv_where && ` AND `.
        ENDIF.
        lv_where = lv_where && lv_field && ` IN LR_GSART`.
      ENDIF.
    ENDIF.
    IF lr_bukrs IS NOT INITIAL.
      lv_field = pick_field( iv_tab = iv_tab iv_synonyms = 'BUKRS/COMPANY_CODE' ).
      IF lv_field IS NOT INITIAL.
        IF lv_where IS NOT INITIAL.
          lv_where = lv_where && ` AND `.
        ENDIF.
        lv_where = lv_where && lv_field && ` IN LR_BUKRS`.
      ENDIF.
    ENDIF.
    IF lr_varea IS NOT INITIAL.
      lv_field = pick_field( iv_tab = iv_tab iv_synonyms = 'VALUATION_AREA' ).
      IF lv_field IS NOT INITIAL.
        IF lv_where IS NOT INITIAL.
          lv_where = lv_where && ` AND `.
        ENDIF.
        lv_where = lv_where && lv_field && ` IN LR_VAREA`.
      ENDIF.
    ENDIF.

    TRY.
        SELECT * FROM (iv_tab) UP TO lv_max ROWS
          INTO CORRESPONDING FIELDS OF TABLE <lt_data>
          WHERE (lv_where).
      CATCH cx_sy_dynamic_osql_error cx_sy_open_sql_db INTO lx_root.
        lv_msg = lx_root->get_text( ).
        MESSAGE lv_msg TYPE 'S' DISPLAY LIKE 'E'.
        RETURN.
    ENDTRY.

    IF lv_max > 0 AND lines( <lt_data> ) >= lv_max.
      MESSAGE 'Limite de linhas atingido: a lista pode estar incompleta' TYPE 'S' DISPLAY LIKE 'W'.
    ENDIF.

    fill_texts( EXPORTING iv_txttab = iv_txttab CHANGING ct_data = <lt_data> ).
  ENDMETHOD.

  METHOD fill_texts.
    TYPES: BEGIN OF ty_map,
             key  TYPE string,
             text TYPE c LENGTH 80,
           END OF ty_map.
    DATA: lo_txt    TYPE REF TO cl_abap_structdescr,
          lo_tabd   TYPE REF TO cl_abap_tabledescr,
          lo_line   TYPE REF TO cl_abap_structdescr,
          lt_fields TYPE ddfields,
          ls_field  TYPE dfies,
          lt_keys   TYPE STANDARD TABLE OF fieldname,
          lv_key    TYPE fieldname,
          lv_lang   TYPE fieldname,
          lv_text   TYPE fieldname,
          lv_where  TYPE string,
          lr_txt    TYPE REF TO data,
          lt_map    TYPE HASHED TABLE OF ty_map WITH UNIQUE KEY key,
          ls_map    TYPE ty_map.
    FIELD-SYMBOLS: <lt_txt> TYPE STANDARD TABLE,
                   <ls_txt> TYPE any,
                   <ls_row> TYPE any,
                   <lv_val> TYPE any.

    IF iv_txttab IS INITIAL OR ct_data IS INITIAL.
      RETURN.
    ENDIF.

    TRY.
        lo_txt ?= cl_abap_typedescr=>describe_by_name( iv_txttab ).
        lo_tabd ?= cl_abap_typedescr=>describe_by_data( ct_data ).
        lo_line ?= lo_tabd->get_table_line_type( ).
      CATCH cx_root.
        RETURN.
    ENDTRY.

    READ TABLE lo_line->components TRANSPORTING NO FIELDS WITH KEY name = gc_txtcol.
    IF sy-subrc <> 0.
      RETURN.
    ENDIF.

    lo_txt->get_ddic_field_list(
      RECEIVING  p_field_list = lt_fields
      EXCEPTIONS OTHERS       = 1 ).
    IF sy-subrc <> 0.
      RETURN.
    ENDIF.

*   Chave da tabela de textos (sem mandante e idioma) e 1º campo de texto
    LOOP AT lt_fields INTO ls_field.
      IF ls_field-datatype = 'CLNT'.
        CONTINUE.
      ENDIF.
      IF ls_field-datatype = 'LANG' AND ls_field-keyflag = abap_true.
        lv_lang = ls_field-fieldname.
        CONTINUE.
      ENDIF.
      IF ls_field-keyflag = abap_true.
        APPEND ls_field-fieldname TO lt_keys.
      ELSEIF lv_text IS INITIAL AND ls_field-inttype = 'C'.
        lv_text = ls_field-fieldname.
      ENDIF.
    ENDLOOP.
    IF lv_lang IS INITIAL OR lv_text IS INITIAL OR lt_keys IS INITIAL.
      RETURN.
    ENDIF.

*   Todos os campos-chave do texto precisam existir na tabela principal
    LOOP AT lt_keys INTO lv_key.
      READ TABLE lo_line->components TRANSPORTING NO FIELDS WITH KEY name = lv_key.
      IF sy-subrc <> 0.
        RETURN.
      ENDIF.
    ENDLOOP.

    CREATE DATA lr_txt TYPE STANDARD TABLE OF (iv_txttab).
    ASSIGN lr_txt->* TO <lt_txt>.
    lv_where = lv_lang && ` = '` && p_spras && `'`.
    TRY.
        SELECT * FROM (iv_txttab) INTO TABLE <lt_txt> WHERE (lv_where).
      CATCH cx_sy_dynamic_osql_error cx_sy_open_sql_db.
        RETURN.
    ENDTRY.

    LOOP AT <lt_txt> ASSIGNING <ls_txt>.
      CLEAR ls_map.
      LOOP AT lt_keys INTO lv_key.
        ASSIGN COMPONENT lv_key OF STRUCTURE <ls_txt> TO <lv_val>.
        ls_map-key = ls_map-key && |{ <lv_val> }| && `|`.
      ENDLOOP.
      ASSIGN COMPONENT lv_text OF STRUCTURE <ls_txt> TO <lv_val>.
      ls_map-text = <lv_val>.
      INSERT ls_map INTO TABLE lt_map.
    ENDLOOP.

    LOOP AT ct_data ASSIGNING <ls_row>.
      CLEAR ls_map.
      LOOP AT lt_keys INTO lv_key.
        ASSIGN COMPONENT lv_key OF STRUCTURE <ls_row> TO <lv_val>.
        ls_map-key = ls_map-key && |{ <lv_val> }| && `|`.
      ENDLOOP.
      READ TABLE lt_map INTO ls_map WITH TABLE KEY key = ls_map-key.
      IF sy-subrc = 0.
        ASSIGN COMPONENT gc_txtcol OF STRUCTURE <ls_row> TO <lv_val>.
        <lv_val> = ls_map-text.
      ENDIF.
    ENDLOOP.
  ENDMETHOD.

  METHOD open_node.
    DATA lv_tab TYPE tabname.
    FIELD-SYMBOLS <ls_node> TYPE ty_node.

    READ TABLE gt_nodes ASSIGNING <ls_node> INDEX iv_index.
    IF sy-subrc <> 0.
      RETURN.
    ENDIF.

    IF <ls_node>-id = 'FIND'.
      show_finder( ).
      RETURN.
    ENDIF.

    IF <ls_node>-tabname IS INITIAL.
      IF <ls_node>-tcode IS NOT INITIAL.
        call_tcode( <ls_node>-tcode ).
        RETURN.
      ENDIF.
*     Etapa sem tabela: aceita o nome digitado (vale só nesta execução)
      lv_tab = ask_table( ).
      IF lv_tab IS INITIAL.
        RETURN.
      ENDIF.
      IF table_exists( lv_tab ) = abap_false.
        MESSAGE 'Tabela não existe neste sistema' TYPE 'S' DISPLAY LIKE 'E'.
        RETURN.
      ENDIF.
      <ls_node>-tabname = lv_tab.
      <ls_node>-linhas  = count_rows( lv_tab ).
      <ls_node>-status  = 'OK (informada)'.
      rv_changed = abap_true.
    ENDIF.

    show_table( iv_tab    = <ls_node>-tabname
                iv_txttab = <ls_node>-txttab
                iv_descr  = <ls_node>-descr
                iv_node   = <ls_node>-id ).
  ENDMETHOD.

  METHOD ask_table.
    DATA: lt_sval TYPE STANDARD TABLE OF sval,
          ls_sval TYPE sval,
          lv_rc   TYPE c LENGTH 1.
    ls_sval-tabname   = 'DD02L'.
    ls_sval-fieldname = 'TABNAME'.
    ls_sval-field_obl = 'X'.
    APPEND ls_sval TO lt_sval.
    CALL FUNCTION 'POPUP_GET_VALUES'
      EXPORTING
        popup_title     = 'Informe a tabela desta etapa'
      IMPORTING
        returncode      = lv_rc
      TABLES
        fields          = lt_sval
      EXCEPTIONS
        error_in_fields = 1
        OTHERS          = 2.
    IF sy-subrc <> 0 OR lv_rc = 'A'.
      RETURN.
    ENDIF.
    READ TABLE lt_sval INTO ls_sval INDEX 1.
    rv_tab = ls_sval-value.
    TRANSLATE rv_tab TO UPPER CASE.
  ENDMETHOD.

  METHOD call_tcode.
    IF iv_tcode IS INITIAL.
      RETURN.
    ENDIF.
    CALL FUNCTION 'AUTHORITY_CHECK_TCODE'
      EXPORTING
        tcode  = iv_tcode
      EXCEPTIONS
        ok     = 0
        not_ok = 2
        OTHERS = 3.
    IF sy-subrc <> 0.
      MESSAGE 'Sem autorização para a transação' TYPE 'S' DISPLAY LIKE 'E'.
      RETURN.
    ENDIF.
    CALL TRANSACTION iv_tcode.
  ENDMETHOD.

  METHOD show_table.
    DATA: lo_view  TYPE REF TO lcl_view,
          lr_data  TYPE REF TO data,
          lv_lines TYPE i,
          lv_title TYPE string.
    FIELD-SYMBOLS <lt_data> TYPE STANDARD TABLE.

    IF table_exists( iv_tab ) = abap_false.
      MESSAGE 'Tabela não existe neste sistema' TYPE 'S' DISPLAY LIKE 'E'.
      RETURN.
    ENDIF.
    IF authorized( iv_tab ) = abap_false.
      MESSAGE 'Sem autorização de exibição para a tabela' TYPE 'S' DISPLAY LIKE 'E'.
      RETURN.
    ENDIF.

    read_table( EXPORTING iv_tab    = iv_tab
                          iv_txttab = iv_txttab
                          iv_where  = iv_where
                IMPORTING er_data   = lr_data ).
    IF lr_data IS INITIAL.
      RETURN.
    ENDIF.
    ASSIGN lr_data->* TO <lt_data>.
    lv_lines = lines( <lt_data> ).
    IF lv_lines = 0.
      MESSAGE 'Nenhuma entrada encontrada para esta seleção' TYPE 'S' DISPLAY LIKE 'W'.
      RETURN.
    ENDIF.

    IF iv_descr IS NOT INITIAL.
      lv_title = |{ iv_descr } - { iv_tab } ({ lv_lines })|.
    ELSE.
      lv_title = |{ iv_tab } ({ lv_lines })|.
    ENDIF.

    CREATE OBJECT lo_view.
    lo_view->mr_data  = lr_data.
    lo_view->mv_kind  = 'T'.
    lo_view->mv_node  = iv_node.
    lo_view->mv_title = lv_title.
    lo_view->display( ).
  ENDMETHOD.

  METHOD drill.
    DATA: lt_links  TYPE ty_links,
          ls_link   TYPE ty_link,
          ls_child  TYPE ty_node,
          lt_val    TYPE STANDARD TABLE OF char80,
          lv_val    TYPE char80,
          lv_choice TYPE sy-tabix,
          lv_where  TYPE string.

    IF iv_node IS INITIAL.
      MESSAGE 'Esta lista não tem nível abaixo' TYPE 'S'.
      RETURN.
    ENDIF.

    LOOP AT gt_links INTO ls_link WHERE de = iv_node.
      APPEND ls_link TO lt_links.
    ENDLOOP.
    IF lt_links IS INITIAL.
      MESSAGE 'Esta etapa não tem nível abaixo' TYPE 'S'.
      RETURN.
    ENDIF.

*   Mais de um caminho possível: o usuário escolhe
    IF lines( lt_links ) > 1.
      LOOP AT lt_links INTO ls_link.
        READ TABLE gt_nodes INTO ls_child WITH KEY id = ls_link-para.
        lv_val = ls_child-descr.
        APPEND lv_val TO lt_val.
      ENDLOOP.
      CALL FUNCTION 'POPUP_WITH_TABLE_DISPLAY'
        EXPORTING
          endpos_col   = 90
          endpos_row   = 14
          startpos_col = 10
          startpos_row = 5
          titletext    = 'Descer para qual etapa?'
        IMPORTING
          choise       = lv_choice
        TABLES
          valuetab     = lt_val
        EXCEPTIONS
          break_off    = 1
          OTHERS       = 2.
      IF sy-subrc <> 0 OR lv_choice = 0.
        RETURN.
      ENDIF.
    ELSE.
      lv_choice = 1.
    ENDIF.

    READ TABLE lt_links INTO ls_link INDEX lv_choice.
    READ TABLE gt_nodes INTO ls_child WITH KEY id = ls_link-para.
    IF ls_child-tabname IS INITIAL.
      MESSAGE 'A etapa de destino ainda não tem tabela: abra-a pela lista inicial' TYPE 'S' DISPLAY LIKE 'W'.
      RETURN.
    ENDIF.
    lv_where = link_where( is_link      = ls_link
                           iv_child_tab = ls_child-tabname
                           is_row       = is_row ).

    IF lv_where IS INITIAL.
      MESSAGE 'Sem campo em comum entre as etapas: destino exibido sem filtro' TYPE 'S' DISPLAY LIKE 'W'.
    ENDIF.

    show_table( iv_tab    = ls_child-tabname
                iv_txttab = ls_child-txttab
                iv_descr  = ls_child-descr
                iv_node   = ls_child-id
                iv_where  = lv_where ).
  ENDMETHOD.

  METHOD show_finder.
    DATA: lo_view TYPE REF TO lcl_view,
          lr_data TYPE REF TO data,
          lt_tabs TYPE STANDARD TABLE OF tabname,
          lv_tab  TYPE tabname,
          ls_find TYPE ty_find.
    FIELD-SYMBOLS <lt_find> TYPE ty_finds.

    CREATE DATA lr_data TYPE ty_finds.
    ASSIGN lr_data->* TO <lt_find>.

*   Só tabelas de customizing (classe de entrega C ou G)
    SELECT tabname FROM dd02l INTO TABLE lt_tabs
      WHERE as4local = 'A'
        AND ( ( tabclass = 'TRANSP' AND contflag IN ('C', 'G') )
           OR tabclass = 'VIEW' )
        AND ( tabname LIKE 'TRDC%' OR tabname LIKE 'TRLC%'
           OR tabname LIKE 'TRAC%' OR tabname LIKE 'TRGC%'
           OR tabname LIKE 'TRSC%' OR tabname LIKE 'TRTM%'
           OR tabname LIKE 'TPMC%' OR tabname LIKE 'AT0%'
           OR tabname LIKE 'AT1%'  OR tabname LIKE 'TZPA%'
           OR tabname LIKE 'TZB0%' OR tabname LIKE 'TZK0%'
           OR tabname LIKE 'TKEDR%' ).
    SORT lt_tabs.

    LOOP AT lt_tabs INTO lv_tab.
      CLEAR ls_find.
      ls_find-tabname = lv_tab.
      SELECT SINGLE ddtext FROM dd02t INTO ls_find-ddtext
        WHERE tabname    = lv_tab
          AND ddlanguage = p_spras
          AND as4local   = 'A'.
      ls_find-linhas = count_rows( lv_tab ).
      APPEND ls_find TO <lt_find>.
    ENDLOOP.

    IF <lt_find> IS INITIAL.
      MESSAGE 'Nenhuma tabela de customizing do TRM encontrada' TYPE 'S' DISPLAY LIKE 'W'.
      RETURN.
    ENDIF.

    CREATE OBJECT lo_view.
    lo_view->mr_data  = lr_data.
    lo_view->mv_kind  = 'F'.
    lo_view->mv_title = 'Tabelas de customizing do TRM neste sistema'.
    lo_view->display( ).
  ENDMETHOD.

  METHOD f4_values.
*   Valores válidos para os filtros da tela: P = tipo de produto,
*   B = empresa, V = área de avaliação.
    DATA: lv_tab   TYPE tabname,
          lv_txt   TYPE tabname,
          lv_field TYPE fieldname,
          lv_tfld  TYPE fieldname,
          lr_data  TYPE REF TO data,
          ls_value TYPE ty_f4.
    FIELD-SYMBOLS: <lt_data> TYPE STANDARD TABLE,
                   <ls_row>  TYPE any,
                   <lv_val>  TYPE any.

    CASE iv_kind.
      WHEN 'P'.
        lv_tab   = first_existing( 'TZPA' ).
        lv_txt   = first_existing( 'TZPAT' ).
        lv_field = pick_field( iv_tab = lv_tab iv_synonyms = 'GSART' ).
        lv_tfld  = gc_txtcol.
      WHEN 'B'.
        lv_tab   = first_existing( 'T001' ).
        lv_field = 'BUKRS'.
        lv_tfld  = 'BUTXT'.
      WHEN 'V'.
        lv_tab   = first_existing( 'TRGC_VAL_AREA' ).
        lv_field = pick_field( iv_tab = lv_tab iv_synonyms = 'VALUATION_AREA' ).
        lv_tfld  = 'VAL_AREA_NAME'.
    ENDCASE.
    IF lv_tab IS INITIAL OR lv_field IS INITIAL.
      RETURN.
    ENDIF.

    read_table( EXPORTING iv_tab      = lv_tab
                          iv_txttab   = lv_txt
                          iv_where    = ``
                          iv_nofilter = abap_true
                IMPORTING er_data     = lr_data ).
    IF lr_data IS INITIAL.
      RETURN.
    ENDIF.
    ASSIGN lr_data->* TO <lt_data>.
    LOOP AT <lt_data> ASSIGNING <ls_row>.
      CLEAR ls_value.
      ASSIGN COMPONENT lv_field OF STRUCTURE <ls_row> TO <lv_val>.
      IF sy-subrc <> 0.
        CONTINUE.
      ENDIF.
      ls_value-code = <lv_val>.
      ASSIGN COMPONENT lv_tfld OF STRUCTURE <ls_row> TO <lv_val>.
      IF sy-subrc = 0.
        ls_value-text = <lv_val>.
      ENDIF.
      APPEND ls_value TO rt_values.
    ENDLOOP.
    SORT rt_values BY code.
    DELETE ADJACENT DUPLICATES FROM rt_values COMPARING code.
  ENDMETHOD.

  METHOD f4_show.
    DATA: lt_values TYPE ty_f4s,
          lt_return TYPE STANDARD TABLE OF ddshretval,
          lv_field  TYPE help_info-dynprofld.

    lt_values = f4_values( iv_kind ).
    IF lt_values IS INITIAL.
      MESSAGE 'Sem valores para a ajuda de busca neste sistema' TYPE 'S' DISPLAY LIKE 'W'.
      RETURN.
    ENDIF.
    lv_field = iv_dynfield.
    CALL FUNCTION 'F4IF_INT_TABLE_VALUE_REQUEST'
      EXPORTING
        retfield        = 'CODE'
        dynpprog        = sy-repid
        dynpnr          = sy-dynnr
        dynprofield     = lv_field
        value_org       = 'S'
      TABLES
        value_tab       = lt_values
        return_tab      = lt_return
      EXCEPTIONS
        parameter_error = 1
        no_values_found = 2
        OTHERS          = 3.
    IF sy-subrc <> 0.
      MESSAGE 'Não foi possível abrir a ajuda de busca' TYPE 'S' DISPLAY LIKE 'W'.
    ENDIF.
  ENDMETHOD.

  METHOD check_range.
*   Devolve o primeiro valor individual (EQ) que não existe no sistema.
    DATA: lt_values TYPE ty_f4s,
          lv_code   TYPE char10.
    FIELD-SYMBOLS: <ls_range>  TYPE any,
                   <lv_option> TYPE any,
                   <lv_low>    TYPE any.

    IF it_range IS INITIAL.
      RETURN.
    ENDIF.
    lt_values = f4_values( iv_kind ).
    IF lt_values IS INITIAL.
      RETURN.                        " sem lista de valores não há como validar
    ENDIF.
    LOOP AT it_range ASSIGNING <ls_range>.
      ASSIGN COMPONENT 'OPTION' OF STRUCTURE <ls_range> TO <lv_option>.
      ASSIGN COMPONENT 'LOW'    OF STRUCTURE <ls_range> TO <lv_low>.
      IF <lv_option> <> 'EQ'.
        CONTINUE.
      ENDIF.
      lv_code = <lv_low>.
      READ TABLE lt_values TRANSPORTING NO FIELDS WITH KEY code = lv_code.
      IF sy-subrc <> 0.
        rv_bad = lv_code.
        RETURN.
      ENDIF.
    ENDLOOP.
  ENDMETHOD.

  METHOD get_fields.
    DATA lo_struct TYPE REF TO cl_abap_structdescr.
    TRY.
        lo_struct ?= cl_abap_typedescr=>describe_by_name( iv_tab ).
      CATCH cx_root.
        RETURN.
    ENDTRY.
    lo_struct->get_ddic_field_list(
      RECEIVING  p_field_list = rt_fields
      EXCEPTIONS OTHERS       = 1 ).
    IF sy-subrc <> 0.
      CLEAR rt_fields.
    ENDIF.
  ENDMETHOD.

  METHOD link_where.
*   Monta o filtro da etapa de destino a partir da linha de origem.
    DATA: lt_items  TYPE STANDARD TABLE OF string,
          lv_item   TYPE string,
          lt_syn    TYPE STANDARD TABLE OF string,
          lv_syn    TYPE string,
          lv_cfield TYPE fieldname,
          lv_value  TYPE string,
          lv_found  TYPE abap_bool,
          lt_fields TYPE ddfields,
          ls_field  TYPE dfies.
    FIELD-SYMBOLS <lv_pval> TYPE any.

*   1) Campos declarados na ligação, quando existem dos dois lados
    SPLIT is_link-campos AT ',' INTO TABLE lt_items.
    LOOP AT lt_items INTO lv_item.
      lv_cfield = pick_field( iv_tab = iv_child_tab iv_synonyms = lv_item ).
      IF lv_cfield IS INITIAL.
        CONTINUE.
      ENDIF.
      SPLIT lv_item AT '/' INTO TABLE lt_syn.
      lv_found = abap_false.
      LOOP AT lt_syn INTO lv_syn.
        CONDENSE lv_syn NO-GAPS.
        ASSIGN COMPONENT lv_syn OF STRUCTURE is_row TO <lv_pval>.
        IF sy-subrc = 0.
          lv_found = abap_true.
          EXIT.
        ENDIF.
      ENDLOOP.
      IF lv_found = abap_false.
        CONTINUE.
      ENDIF.
      lv_value = |{ <lv_pval> }|.
      IF rv_where IS NOT INITIAL.
        rv_where = rv_where && ` AND `.
      ENDIF.
      rv_where = rv_where && lv_cfield && ` = ` && cl_abap_dyn_prg=>quote( lv_value ).
    ENDLOOP.
    IF rv_where IS NOT INITIAL.
      RETURN.
    ENDIF.

*   2) Sem campo declarado: campos-chave do destino com o mesmo nome
*      na linha de origem
    lt_fields = get_fields( iv_child_tab ).
    LOOP AT lt_fields INTO ls_field WHERE keyflag = abap_true.
      IF ls_field-datatype = 'CLNT'.
        CONTINUE.
      ENDIF.
      ASSIGN COMPONENT ls_field-fieldname OF STRUCTURE is_row TO <lv_pval>.
      IF sy-subrc <> 0.
        CONTINUE.
      ENDIF.
      IF <lv_pval> IS INITIAL.
        CONTINUE.
      ENDIF.
      lv_value = |{ <lv_pval> }|.
      IF rv_where IS NOT INITIAL.
        rv_where = rv_where && ` AND `.
      ENDIF.
      rv_where = rv_where && ls_field-fieldname && ` = ` && cl_abap_dyn_prg=>quote( lv_value ).
    ENDLOOP.
  ENDMETHOD.

  METHOD show_ficha.
*   Tudo o que está ligado ao tipo de produto, numa lista só.
    DATA: lo_view    TYPE REF TO lcl_view,
          lr_data    TYPE REF TO data,
          ls_node    TYPE ty_node,
          ls_skip    TYPE ty_node,
          ls_ficha   TYPE ty_ficha,
          lt_skipped TYPE ty_nodes.
    FIELD-SYMBOLS <lt_ficha> TYPE ty_fichas.

    IF s_gsart[] IS INITIAL.
      MESSAGE 'Informe o tipo de produto para a ficha' TYPE 'S' DISPLAY LIKE 'E'.
      RETURN.
    ENDIF.
    READ TABLE gt_nodes INTO ls_node WITH KEY id = 'PROD'.
    IF ls_node-tabname IS INITIAL.
      MESSAGE 'Tabela de tipos de produto não encontrada' TYPE 'S' DISPLAY LIKE 'E'.
      RETURN.
    ENDIF.

    CREATE DATA lr_data TYPE ty_fichas.
    ASSIGN lr_data->* TO <lt_ficha>.

    add_ficha_rows( EXPORTING is_node  = ls_node
                              iv_where = ``
                              iv_level = 0
                    CHANGING  ct_ficha   = <lt_ficha>
                              ct_skipped = lt_skipped ).

    IF <lt_ficha> IS INITIAL.
      MESSAGE 'Tipo de produto não encontrado' TYPE 'S' DISPLAY LIKE 'W'.
      RETURN.
    ENDIF.

*   Etapas que a ficha não conseguiu alcançar
    LOOP AT lt_skipped INTO ls_skip.
      CLEAR ls_ficha.
      ls_ficha-etapa   = ls_skip-descr.
      ls_ficha-tabname = ls_skip-tabname.
      ls_ficha-node    = ls_skip-id.
      IF ls_skip-tabname IS INITIAL.
        ls_ficha-dados = 'NÃO ALCANÇADA: etapa sem tabela identificada'.
      ELSE.
        ls_ficha-dados = 'NÃO ALCANÇADA: sem campo em comum com a etapa anterior'.
      ENDIF.
      APPEND ls_ficha TO <lt_ficha>.
    ENDLOOP.

    CREATE OBJECT lo_view.
    lo_view->mr_data  = lr_data.
    lo_view->mv_kind  = 'P'.
    lo_view->mv_title = 'Ficha do tipo de produto - configuração ligada'.
    lo_view->display( ).
  ENDMETHOD.

  METHOD add_ficha_rows.
*   Lê as linhas de uma etapa, acrescenta à ficha e desce a partir de cada uma.
    DATA: lr_data   TYPE REF TO data,
          lt_fields TYPE ddfields,
          ls_field  TYPE dfies,
          ls_ficha  TYPE ty_ficha,
          lv_chave  TYPE string,
          lv_dados  TYPE string,
          lv_next   TYPE i,
          lv_cap    TYPE i.
    FIELD-SYMBOLS: <lt_data> TYPE STANDARD TABLE,
                   <ls_row>  TYPE any,
                   <lv_val>  TYPE any.

    lv_cap = p_max.
    IF lv_cap <= 0.
      lv_cap = 20000.
    ENDIF.
    IF lines( ct_ficha ) >= lv_cap.
      RETURN.
    ENDIF.
    IF authorized( is_node-tabname ) = abap_false.
      RETURN.
    ENDIF.

    read_table( EXPORTING iv_tab    = is_node-tabname
                          iv_txttab = is_node-txttab
                          iv_where  = iv_where
                IMPORTING er_data   = lr_data ).
    IF lr_data IS INITIAL.
      RETURN.
    ENDIF.
    ASSIGN lr_data->* TO <lt_data>.
    lt_fields = get_fields( is_node-tabname ).
    lv_next   = iv_level + 1.

    LOOP AT <lt_data> ASSIGNING <ls_row>.
      IF lines( ct_ficha ) >= lv_cap.
        EXIT.
      ENDIF.
      CLEAR: ls_ficha, lv_chave, lv_dados.
      ls_ficha-nivel   = iv_level.
      ls_ficha-etapa   = repeat( val = `. ` occ = iv_level ) && is_node-descr.
      ls_ficha-tabname = is_node-tabname.
      ls_ficha-node    = is_node-id.
      LOOP AT lt_fields INTO ls_field.
        IF ls_field-datatype = 'CLNT'.
          CONTINUE.
        ENDIF.
        ASSIGN COMPONENT ls_field-fieldname OF STRUCTURE <ls_row> TO <lv_val>.
        IF sy-subrc <> 0.
          CONTINUE.
        ENDIF.
        IF ls_field-keyflag = abap_true.
          lv_chave = lv_chave && |{ ls_field-fieldname }={ <lv_val> }  |.
        ELSEIF <lv_val> IS NOT INITIAL.
          lv_dados = lv_dados && |{ ls_field-fieldname }={ <lv_val> }  |.
        ENDIF.
      ENDLOOP.
      ls_ficha-chave = lv_chave.
      ls_ficha-dados = lv_dados.
      ASSIGN COMPONENT gc_txtcol OF STRUCTURE <ls_row> TO <lv_val>.
      IF sy-subrc = 0.
        ls_ficha-descr = <lv_val>.
      ENDIF.
      APPEND ls_ficha TO ct_ficha.

      walk( EXPORTING iv_node  = is_node-id
                      is_row   = <ls_row>
                      iv_level = lv_next
            CHANGING  ct_ficha   = ct_ficha
                      ct_skipped = ct_skipped ).
    ENDLOOP.
  ENDMETHOD.

  METHOD walk.
    DATA: ls_link  TYPE ty_link,
          ls_child TYPE ty_node,
          lv_where TYPE string.

    LOOP AT gt_links INTO ls_link WHERE de = iv_node.
      READ TABLE gt_nodes INTO ls_child WITH KEY id = ls_link-para.
      IF sy-subrc <> 0.
        CONTINUE.
      ENDIF.
      IF ls_child-tabname IS INITIAL.
        READ TABLE ct_skipped TRANSPORTING NO FIELDS WITH KEY id = ls_child-id.
        IF sy-subrc <> 0.
          APPEND ls_child TO ct_skipped.
        ENDIF.
        CONTINUE.
      ENDIF.
      lv_where = link_where( is_link      = ls_link
                             iv_child_tab = ls_child-tabname
                             is_row       = is_row ).
      IF lv_where IS INITIAL.
*       Sem filtro não desce: evitaria despejar a tabela inteira na ficha
        READ TABLE ct_skipped TRANSPORTING NO FIELDS WITH KEY id = ls_child-id.
        IF sy-subrc <> 0.
          APPEND ls_child TO ct_skipped.
        ENDIF.
        CONTINUE.
      ENDIF.
      add_ficha_rows( EXPORTING is_node  = ls_child
                                iv_where = lv_where
                                iv_level = iv_level
                      CHANGING  ct_ficha   = ct_ficha
                                ct_skipped = ct_skipped ).
    ENDLOOP.
  ENDMETHOD.

ENDCLASS.

*----------------------------------------------------------------------*
CLASS lcl_view IMPLEMENTATION.

  METHOD display.
    DATA: lx_salv TYPE REF TO cx_salv_error,
          lv_msg  TYPE string,
          lo_grid TYPE REF TO cl_salv_form_layout_grid,
          lo_logo TYPE REF TO cl_salv_form_layout_logo,
          lv_info TYPE string.
    FIELD-SYMBOLS <lt_data> TYPE STANDARD TABLE.

    ASSIGN mr_data->* TO <lt_data>.
    TRY.
        cl_salv_table=>factory(
          IMPORTING r_salv_table = mo_salv
          CHANGING  t_table      = <lt_data> ).

        mo_salv->get_functions( )->set_all( abap_true ).
        mo_salv->get_columns( )->set_optimize( abap_true ).
        mo_salv->get_display_settings( )->set_list_header( mv_title ).
        mo_salv->get_display_settings( )->set_striped_pattern( abap_true ).
        mo_salv->get_selections( )->set_selection_mode( if_salv_c_selection_mode=>row_column ).

        CASE mv_kind.
          WHEN 'N'.
            set_col( iv_name = 'ETAPA'    iv_text = 'Etapa' ).
            set_col( iv_name = 'FAIXA'    iv_text = 'Bloco' ).
            set_col( iv_name = 'DESCR'    iv_text = 'Etapa da configuração' iv_hotspot = abap_true ).
            set_col( iv_name = 'TABNAME'  iv_text = 'Tabela' ).
            set_col( iv_name = 'LINHAS'   iv_text = 'Entradas' ).
            set_col( iv_name = 'STATUS'   iv_text = 'Situação' ).
            set_col( iv_name = 'TCODE'    iv_text = 'Transação' iv_hotspot = abap_true ).
            set_col( iv_name = 'NOTA'     iv_text = 'Observação' ).
            set_col( iv_name = 'ID'       iv_text = 'ID' iv_hide = abap_true ).
            set_col( iv_name = 'TXTTAB'   iv_text = 'Tabela de textos' iv_hide = abap_true ).
            set_col( iv_name = 'CANDS'    iv_text = 'Candidatas' iv_hide = abap_true ).
            set_col( iv_name = 'TXTCANDS' iv_text = 'Cand. textos' iv_hide = abap_true ).
          WHEN 'T'.
            set_col( iv_name = gc_txtcol  iv_text = 'Descrição' ).
          WHEN 'F'.
            set_col( iv_name = 'LINHAS'   iv_text = 'Entradas' ).
          WHEN 'R'.
            set_col( iv_name = 'GSART'        iv_text = 'Tp.produto' ).
            set_col( iv_name = 'GSART_TXT'    iv_text = 'Denominação do produto' ).
            set_col( iv_name = 'SANLF'        iv_text = 'Categoria de produto' ).
            set_col( iv_name = 'SFHAART'      iv_text = 'Tipo de transação' ).
            set_col( iv_name = 'SFHAART_TXT'  iv_text = 'Denominação da transação' ).
            set_col( iv_name = 'SKOART'       iv_text = 'Tipo de condição' ).
            set_col( iv_name = 'SKOART_TXT'   iv_text = 'Denominação da condição' ).
            set_col( iv_name = 'SBEWART'      iv_text = 'Tipo de movimento' ).
            set_col( iv_name = 'SBEWART_TXT'  iv_text = 'Denominação do movimento' ).
            set_col( iv_name = 'ORIGEM'       iv_text = 'Origem do movimento' ).
            set_col( iv_name = 'DIRECAO'      iv_text = 'Direção' ).
            set_col( iv_name = 'DFT'          iv_text = 'Tipo de atualização' ).
            set_col( iv_name = 'DFT_TXT'      iv_text = 'Descr. tipo de atualização' ).
            set_col( iv_name = 'SZART'        iv_text = 'Operação pagamento' ).
            set_col( iv_name = 'POSTRULE'     iv_text = 'Esquema contábil' ).
            set_col( iv_name = 'POSTRULE_TXT' iv_text = 'Denominação do esquema' ).
            set_col( iv_name = 'BLART'        iv_text = 'Tipo de documento' ).
            set_col( iv_name = 'D_KEY'        iv_text = 'Chave débito' ).
            set_col( iv_name = 'D_SYM'        iv_text = 'Símbolo débito' ).
            set_col( iv_name = 'D_SYM_TXT'    iv_text = 'Denominação símbolo débito' ).
            set_col( iv_name = 'D_CONTAS'     iv_text = 'Contas do Razão a débito' ).
            set_col( iv_name = 'C_KEY'        iv_text = 'Chave crédito' ).
            set_col( iv_name = 'C_SYM'        iv_text = 'Símbolo crédito' ).
            set_col( iv_name = 'C_SYM_TXT'    iv_text = 'Denominação símbolo crédito' ).
            set_col( iv_name = 'C_CONTAS'     iv_text = 'Contas do Razão a crédito' ).
            set_col( iv_name = 'SITUACAO'     iv_text = 'Situação' ).
          WHEN 'P'.
            set_col( iv_name = 'NIVEL'    iv_text = 'Nível' ).
            set_col( iv_name = 'ETAPA'    iv_text = 'Etapa da configuração' ).
            set_col( iv_name = 'TABNAME'  iv_text = 'Tabela' ).
            set_col( iv_name = 'CHAVE'    iv_text = 'Chave' ).
            set_col( iv_name = 'DESCR'    iv_text = 'Descrição' ).
            set_col( iv_name = 'DADOS'    iv_text = 'Demais campos preenchidos' ).
            set_col( iv_name = 'NODE'     iv_text = 'ID' iv_hide = abap_true ).
        ENDCASE.

*       Cabeçalho: título, sistema e logo à direita
        lv_info = |Dexterity - Explorador da configuração do TRM - { sy-sysid }/{ sy-mandt } - { sy-datum DATE = USER }|.
        CREATE OBJECT lo_grid.
        lo_grid->create_header_information( row = 1 column = 1 text = mv_title ).
        lo_grid->create_text( row = 2 column = 1 text = lv_info ).
        CREATE OBJECT lo_logo.
        lo_logo->set_left_content( lo_grid ).
        lo_logo->set_right_logo( gc_logo ).
        mo_salv->set_top_of_list( lo_logo ).

        SET HANDLER on_double_click FOR mo_salv->get_event( ).
        SET HANDLER on_link_click   FOR mo_salv->get_event( ).

        mo_salv->display( ).
      CATCH cx_salv_error INTO lx_salv.
        lv_msg = lx_salv->get_text( ).
        MESSAGE lv_msg TYPE 'I'.
    ENDTRY.
  ENDMETHOD.

  METHOD set_col.
    DATA: lo_col    TYPE REF TO cl_salv_column_table,
          lv_name   TYPE lvc_fname,
          lv_long   TYPE scrtext_l,
          lv_medium TYPE scrtext_m,
          lv_short  TYPE scrtext_s.
    lv_name   = iv_name.
    lv_long   = iv_text.
    lv_medium = iv_text.
    lv_short  = iv_text.
    TRY.
        lo_col ?= mo_salv->get_columns( )->get_column( lv_name ).
        lo_col->set_long_text( lv_long ).
        lo_col->set_medium_text( lv_medium ).
        lo_col->set_short_text( lv_short ).
        IF iv_hotspot = abap_true.
          lo_col->set_cell_type( if_salv_c_cell_type=>hotspot ).
        ENDIF.
        IF iv_hide = abap_true.
          lo_col->set_visible( abap_false ).
        ENDIF.
      CATCH cx_salv_not_found.
        RETURN.                      " coluna não existe nesta lista
    ENDTRY.
  ENDMETHOD.

  METHOD on_link_click.
    DATA ls_node TYPE ty_node.
    IF mv_kind <> 'N'.
      RETURN.
    ENDIF.
    READ TABLE lcl_app=>gt_nodes INTO ls_node INDEX row.
    IF sy-subrc <> 0.
      RETURN.
    ENDIF.
    IF column = 'TCODE'.
      lcl_app=>call_tcode( ls_node-tcode ).
    ELSE.
      IF lcl_app=>open_node( row ) = abap_true.
        mo_salv->refresh( ).
      ENDIF.
    ENDIF.
  ENDMETHOD.

  METHOD on_double_click.
    DATA lv_tab TYPE tabname.
    FIELD-SYMBOLS: <lt_data> TYPE STANDARD TABLE,
                   <ls_row>  TYPE any,
                   <lv_tab>  TYPE any,
                   <lv_node> TYPE any.

    IF row <= 0.
      RETURN.
    ENDIF.

    CASE mv_kind.
      WHEN 'N'.
        IF lcl_app=>open_node( row ) = abap_true.
          mo_salv->refresh( ).
        ENDIF.
      WHEN 'T'.
        ASSIGN mr_data->* TO <lt_data>.
        READ TABLE <lt_data> ASSIGNING <ls_row> INDEX row.
        IF sy-subrc = 0.
          lcl_app=>drill( iv_node = mv_node is_row = <ls_row> ).
        ENDIF.
      WHEN 'F'.
        ASSIGN mr_data->* TO <lt_data>.
        READ TABLE <lt_data> ASSIGNING <ls_row> INDEX row.
        IF sy-subrc = 0.
          ASSIGN COMPONENT 'TABNAME' OF STRUCTURE <ls_row> TO <lv_tab>.
          lv_tab = <lv_tab>.
          lcl_app=>show_table( iv_tab = lv_tab ).
        ENDIF.
      WHEN 'P'.
*       Na ficha, duplo clique abre a tabela inteira daquela etapa
        ASSIGN mr_data->* TO <lt_data>.
        READ TABLE <lt_data> ASSIGNING <ls_row> INDEX row.
        IF sy-subrc = 0.
          ASSIGN COMPONENT 'TABNAME' OF STRUCTURE <ls_row> TO <lv_tab>.
          lv_tab = <lv_tab>.
          ASSIGN COMPONENT 'NODE' OF STRUCTURE <ls_row> TO <lv_node>.
          IF lv_tab IS NOT INITIAL.
            lcl_app=>show_table( iv_tab = lv_tab iv_node = <lv_node> ).
          ENDIF.
        ENDIF.
    ENDCASE.
  ENDMETHOD.

ENDCLASS.

*----------------------------------------------------------------------*
CLASS lcl_rel IMPLEMENTATION.

  METHOD run.
    TYPES: BEGIN OF ty_pair,
             skoart  TYPE c LENGTH 4,
             sbewart TYPE tzb0a-sbewart,
             origem  TYPE c LENGTH 40,
           END OF ty_pair.
    DATA: lt_tzpa   TYPE STANDARD TABLE OF tzpa,
          ls_tzpa   TYPE tzpa,
          lt_at10   TYPE STANDARD TABLE OF at10,
          ls_at10   TYPE at10,
          ls_tzpat  TYPE tzpat,
          ls_at10t  TYPE at10t,
          ls_tzk01  TYPE tzk01,
          lr_ktopl  TYPE RANGE OF t001-ktopl,
          ls_ktopl  LIKE LINE OF lr_ktopl,
          lv_ktopl  TYPE t001-ktopl,
          ls_gen    TYPE ty_gen,
          lt_cf     TYPE STANDARD TABLE OF ty_pair,
          ls_cf     TYPE ty_pair,
          lt_pairs  TYPE STANDARD TABLE OF ty_pair,
          ls_pair   TYPE ty_pair,
          ls_base   TYPE ty_rel,
          ls_row    TYPE ty_rel,
          lv_skoart TYPE tzk01-skoart,
          lv_prefix TYPE string,
          lv_own    TYPE abap_bool,
          lv_found  TYPE abap_bool,
          lv_ok     TYPE abap_bool,
          lo_view   TYPE REF TO lcl_view.

    CLEAR gt_rel.

*   Tabelas informadas na tela (ainda não confirmadas no dicionário)
    load_generic( EXPORTING iv_tab = p_tmovt iv_need = 'GSART,SFHAART,SBEWART'
                  IMPORTING et_data = gt_movt ev_ok = lv_ok ).
    IF lv_ok = abap_false.
      MESSAGE 'Informe a tabela de movimentos por transação (produto, transação, movimento)' TYPE 'S' DISPLAY LIKE 'E'.
      RETURN.
    ENDIF.
    load_generic( EXPORTING iv_tab = p_tassg iv_need = 'SBEWART,DFT'
                  IMPORTING et_data = gt_assg ev_ok = lv_ok ).
*   Sem essa tabela a relação para no tipo de movimento
    gv_noassg = boolc( lv_ok = abap_false ).
    IF p_tcont IS NOT INITIAL.
      load_generic( EXPORTING iv_tab = p_tcont iv_need = 'GSART,SFHAART,SKOART'
                    IMPORTING et_data = gt_cont ev_ok = lv_ok ).
      IF lv_ok = abap_false.
        MESSAGE 'Tabela de condições por transação não pôde ser lida' TYPE 'S' DISPLAY LIKE 'E'.
        RETURN.
      ENDIF.
    ENDIF.

*   Tabelas confirmadas
    SELECT * FROM tzpa INTO TABLE lt_tzpa WHERE gsart IN s_gsart[].
    IF lt_tzpa IS INITIAL.
      MESSAGE 'Nenhum tipo de produto encontrado' TYPE 'S' DISPLAY LIKE 'W'.
      RETURN.
    ENDIF.
    SORT lt_tzpa BY gsart.
    SELECT * FROM at10 INTO TABLE lt_at10 WHERE sgsart IN s_gsart[].
    SORT lt_at10 BY sgsart sfhaart.
    SELECT * FROM tzpat INTO TABLE gt_tzpat WHERE spras = p_spras.
    SELECT * FROM at10t INTO TABLE gt_at10t WHERE spras = p_spras AND sgsart IN s_gsart[].
    SELECT * FROM tzb0t INTO TABLE gt_tzb0t WHERE sspras = p_spras.
    SELECT * FROM tzk01 INTO TABLE gt_tzk01.
    SELECT * FROM tzk0a INTO TABLE gt_tzk0a WHERE spras = p_spras.
    SELECT * FROM trdc_dflowtype_t INTO TABLE gt_dftt WHERE spras = p_spras.
    SELECT * FROM trac_dftrule1 INTO TABLE gt_rule.
    SELECT * FROM trac_postrule INTO TABLE gt_post.
    SELECT * FROM trac_postrule_t INTO TABLE gt_postt WHERE spras = p_spras.
    SELECT * FROM trac_accsymb_t INTO TABLE gt_symt WHERE spras = p_spras.

*   Contas: filtra pela área de avaliação e pelo plano de contas da empresa
    IF s_bukrs[] IS NOT INITIAL.
      SELECT ktopl FROM t001 INTO lv_ktopl WHERE bukrs IN s_bukrs[].
        ls_ktopl-sign   = 'I'.
        ls_ktopl-option = 'EQ'.
        ls_ktopl-low    = lv_ktopl.
        COLLECT ls_ktopl INTO lr_ktopl.
      ENDSELECT.
    ENDIF.
    SELECT * FROM tracc_accsymbrep INTO TABLE gt_rep
      WHERE valuation_area IN s_varea[]
        AND chart_of_acc   IN lr_ktopl.

    LOOP AT lt_tzpa INTO ls_tzpa.
      CLEAR: ls_base, ls_tzpat.
      ls_base-gsart = ls_tzpa-gsart.
      ls_base-sanlf = ls_tzpa-sanlf.
      READ TABLE gt_tzpat INTO ls_tzpat WITH KEY gsart = ls_tzpa-gsart.
      ls_base-gsart_txt = ls_tzpat-ltx.

      LOOP AT lt_at10 INTO ls_at10 WHERE sgsart = ls_tzpa-gsart.
        CLEAR ls_at10t.
        ls_base-sfhaart = ls_at10-sfhaart.
        READ TABLE gt_at10t INTO ls_at10t WITH KEY sgsart = ls_at10-sgsart sfhaart = ls_at10-sfhaart.
        ls_base-sfhaart_txt = ls_at10t-xtext.

*       Contas próprias: classificação contábil que começa por produto + transação
        lv_prefix = ls_tzpa-gsart && ls_at10-sfhaart.
        lv_own    = has_own( lv_prefix ).

*       Condições da transação e o movimento que cada uma gera
        CLEAR: lt_cf, lt_pairs.
        LOOP AT gt_cont INTO ls_gen WHERE gsart = ls_tzpa-gsart AND sfhaart = ls_at10-sfhaart.
          CLEAR: ls_cf, ls_tzk01.
          lv_skoart = ls_gen-skoart.
          ls_cf-skoart = lv_skoart.
          READ TABLE gt_tzk01 INTO ls_tzk01 WITH KEY rantyp = ls_tzpa-rantyp skoart = lv_skoart.
          ls_cf-sbewart = ls_tzk01-sbewart1.
          APPEND ls_cf TO lt_cf.
        ENDLOOP.

*       Movimentos atribuídos, com as condições que os geram
        LOOP AT gt_movt INTO ls_gen WHERE gsart = ls_tzpa-gsart AND sfhaart = ls_at10-sfhaart.
          lv_found = abap_false.
          LOOP AT lt_cf INTO ls_cf WHERE sbewart = ls_gen-sbewart.
            CLEAR ls_pair.
            ls_pair-skoart  = ls_cf-skoart.
            ls_pair-sbewart = ls_gen-sbewart.
            ls_pair-origem  = 'Movimento e condição'.
            APPEND ls_pair TO lt_pairs.
            lv_found = abap_true.
          ENDLOOP.
          IF lv_found = abap_false.
            CLEAR ls_pair.
            ls_pair-sbewart = ls_gen-sbewart.
            ls_pair-origem  = 'Movimento'.
            APPEND ls_pair TO lt_pairs.
          ENDIF.
        ENDLOOP.

*       Condições cujo movimento não está atribuído à transação
        LOOP AT lt_cf INTO ls_cf.
          CLEAR ls_pair.
          ls_pair-skoart  = ls_cf-skoart.
          ls_pair-sbewart = ls_cf-sbewart.
          IF ls_cf-sbewart IS INITIAL.
            ls_pair-origem = 'Condição'.
            APPEND ls_pair TO lt_pairs.
          ELSE.
            READ TABLE gt_movt TRANSPORTING NO FIELDS
              WITH KEY gsart = ls_tzpa-gsart sfhaart = ls_at10-sfhaart sbewart = ls_cf-sbewart.
            IF sy-subrc <> 0.
              ls_pair-origem = 'Condição (movimento não atribuído)'.
              APPEND ls_pair TO lt_pairs.
            ENDIF.
          ENDIF.
        ENDLOOP.

        IF lt_pairs IS INITIAL.
          ls_row = ls_base.
          ls_row-origem   = 'Sem movimento nem condição'.
          ls_row-situacao = 'Transação sem movimento'.
          APPEND ls_row TO gt_rel.
          CONTINUE.
        ENDIF.

        LOOP AT lt_pairs INTO ls_pair.
          ls_row = ls_base.
          ls_row-skoart  = ls_pair-skoart.
          ls_row-sbewart = ls_pair-sbewart.
          ls_row-origem  = ls_pair-origem.
          emit_pair( is_row    = ls_row
                     iv_rantyp = ls_tzpa-rantyp
                     iv_prefix = lv_prefix
                     iv_own    = lv_own ).
        ENDLOOP.
      ENDLOOP.
    ENDLOOP.

    IF gt_rel IS INITIAL.
      MESSAGE 'Nenhuma linha gerada para a seleção' TYPE 'S' DISPLAY LIKE 'W'.
      RETURN.
    ENDIF.

    CREATE OBJECT lo_view.
    GET REFERENCE OF gt_rel INTO lo_view->mr_data.
    lo_view->mv_kind  = 'R'.
    lo_view->mv_title = 'Relação por tipo de produto'.
    IF gv_noassg = abap_true.
      MESSAGE 'Tabela movimento + direção -> atualização não informada: a relação para no movimento' TYPE 'S' DISPLAY LIKE 'W'.
    ENDIF.
    lo_view->display( ).
  ENDMETHOD.

  METHOD emit_pair.
    DATA: ls_row    TYPE ty_rel,
          ls_tzb0t  TYPE tzb0t,
          ls_tzk0a  TYPE tzk0a,
          ls_dftt   TYPE trdc_dflowtype_t,
          ls_gen    TYPE ty_gen,
          lv_skoart TYPE tzk01-skoart,
          lv_count  TYPE i.

    ls_row = is_row.
    IF ls_row-skoart IS NOT INITIAL.
      lv_skoart = ls_row-skoart.
      READ TABLE gt_tzk0a INTO ls_tzk0a WITH KEY rantyp = iv_rantyp skoart = lv_skoart.
      IF sy-subrc = 0.
        ls_row-skoart_txt = ls_tzk0a-xkoartl.
      ENDIF.
    ENDIF.
    IF ls_row-sbewart IS INITIAL.
      ls_row-situacao = 'Condição sem movimento gerado'.
      APPEND ls_row TO gt_rel.
      RETURN.
    ENDIF.
    READ TABLE gt_tzb0t INTO ls_tzb0t WITH KEY rantyp = iv_rantyp sbewart = ls_row-sbewart.
    IF sy-subrc = 0.
      ls_row-sbewart_txt = ls_tzb0t-xbewart.
    ENDIF.

*   Movimento + direção -> tipo de atualização
    LOOP AT gt_assg INTO ls_gen
         WHERE sbewart = ls_row-sbewart
           AND ( rantyp = iv_rantyp OR rantyp = space ).
      lv_count = lv_count + 1.
      CLEAR ls_dftt.
      ls_row-direcao = ls_gen-direc.
      ls_row-dft     = ls_gen-dft.
      READ TABLE gt_dftt INTO ls_dftt WITH KEY dis_flowtype = ls_row-dft.
      ls_row-dft_txt = ls_dftt-dis_flowtypetext.
      emit_dft( is_row = ls_row iv_prefix = iv_prefix iv_own = iv_own ).
    ENDLOOP.
    IF gv_noassg = abap_true.
      ls_row-situacao = 'Informar tabela movimento x atualização'.
      APPEND ls_row TO gt_rel.
    ELSEIF lv_count = 0.
      ls_row-situacao = 'Movimento sem tipo de atualização'.
      APPEND ls_row TO gt_rel.
    ENDIF.
  ENDMETHOD.

  METHOD emit_dft.
    DATA: ls_row   TYPE ty_rel,
          ls_rule  TYPE trac_dftrule1,
          ls_post  TYPE trac_postrule,
          ls_postt TYPE trac_postrule_t,
          ls_symt  TYPE trac_accsymb_t,
          lv_count TYPE i.

    LOOP AT gt_rule INTO ls_rule WHERE dis_flowtype = is_row-dft.
      lv_count = lv_count + 1.
      ls_row = is_row.
      CLEAR: ls_post, ls_postt.
      ls_row-szart    = ls_rule-szart.
      ls_row-postrule = ls_rule-posting_rule.
      READ TABLE gt_postt INTO ls_postt WITH KEY posting_rule = ls_rule-posting_rule.
      ls_row-postrule_txt = ls_postt-post_rule_text.
      READ TABLE gt_post INTO ls_post WITH KEY posting_rule = ls_rule-posting_rule.
      IF sy-subrc <> 0.
        ls_row-situacao = 'Esquema contábil não cadastrado'.
        APPEND ls_row TO gt_rel.
        CONTINUE.
      ENDIF.
      ls_row-blart = ls_post-document_type.
      ls_row-d_key = ls_post-d_posting_key.
      ls_row-d_sym = ls_post-d_acc_symbol.
      ls_row-c_key = ls_post-c_posting_key.
      ls_row-c_sym = ls_post-c_acc_symbol.
      CLEAR ls_symt.
      READ TABLE gt_symt INTO ls_symt WITH KEY acc_symbol = ls_post-d_acc_symbol.
      ls_row-d_sym_txt = ls_symt-acc_symbol_text.
      CLEAR ls_symt.
      READ TABLE gt_symt INTO ls_symt WITH KEY acc_symbol = ls_post-c_acc_symbol.
      ls_row-c_sym_txt = ls_symt-acc_symbol_text.
      ls_row-d_contas = accounts( iv_symbol = ls_post-d_acc_symbol iv_prefix = iv_prefix ).
      ls_row-c_contas = accounts( iv_symbol = ls_post-c_acc_symbol iv_prefix = iv_prefix ).

      IF iv_own = abap_false.
        ls_row-situacao = 'Transação sem conta do Razão'.
      ELSEIF ls_row-d_contas IS INITIAL AND ls_row-c_contas IS INITIAL.
        ls_row-situacao = 'Falta conta a débito e a crédito'.
      ELSEIF ls_row-d_contas IS INITIAL.
        ls_row-situacao = 'Falta conta a débito'.
      ELSEIF ls_row-c_contas IS INITIAL.
        ls_row-situacao = 'Falta conta a crédito'.
      ELSE.
        ls_row-situacao = 'Completa'.
      ENDIF.
      APPEND ls_row TO gt_rel.
    ENDLOOP.

    IF lv_count = 0.
      ls_row = is_row.
      ls_row-situacao = 'Atualização sem esquema contábil'.
      APPEND ls_row TO gt_rel.
    ENDIF.
  ENDMETHOD.

  METHOD accounts.
*   Contas do símbolo: primeiro as da classificação contábil do produto
*   (prefixo produto + transação); se não houver, as genéricas.
    DATA: ls_rep     TYPE tracc_accsymbrep,
          lt_acc     TYPE STANDARD TABLE OF tracc_accsymbrep-gl_account,
          lv_acc     TYPE tracc_accsymbrep-gl_account,
          lv_pattern TYPE string,
          lv_generic TYPE abap_bool.

    IF iv_symbol IS INITIAL.
      RETURN.
    ENDIF.
    lv_pattern = iv_prefix && '*'.
    LOOP AT gt_rep INTO ls_rep WHERE acc_symbol = iv_symbol AND aa_ref CP lv_pattern.
      COLLECT ls_rep-gl_account INTO lt_acc.
    ENDLOOP.
    IF lt_acc IS INITIAL.
      lv_generic = abap_true.
      LOOP AT gt_rep INTO ls_rep WHERE acc_symbol = iv_symbol AND aa_ref = space.
        COLLECT ls_rep-gl_account INTO lt_acc.
      ENDLOOP.
    ENDIF.
    SORT lt_acc.
    LOOP AT lt_acc INTO lv_acc.
      IF rv_list IS NOT INITIAL.
        rv_list = rv_list && `; `.
      ENDIF.
      rv_list = rv_list && lv_acc.
    ENDLOOP.
    IF lv_generic = abap_true AND rv_list IS NOT INITIAL.
      rv_list = rv_list && ` (genérica)`.
    ENDIF.
  ENDMETHOD.

  METHOD has_own.
    DATA lv_pattern TYPE string.
    lv_pattern = iv_prefix && '*'.
    LOOP AT gt_rep TRANSPORTING NO FIELDS WHERE aa_ref CP lv_pattern.
      rv_ok = abap_true.
      RETURN.
    ENDLOOP.
  ENDMETHOD.

  METHOD find_field.
    DATA: ls_field TYPE dfies,
          lv_names TYPE string,
          lv_rolls TYPE string,
          lv_token TYPE string.
    lv_names = ',' && iv_names && ','.
    lv_rolls = ',' && iv_rolls && ','.
    LOOP AT it_fields INTO ls_field.
      lv_token = ',' && ls_field-fieldname && ','.
      IF lv_names CS lv_token.
        rv_field = ls_field-fieldname.
        RETURN.
      ENDIF.
      IF ls_field-rollname IS NOT INITIAL.
        lv_token = ',' && ls_field-rollname && ','.
        IF lv_rolls CS lv_token.
          rv_field = ls_field-fieldname.
          RETURN.
        ENDIF.
      ENDIF.
    ENDLOOP.
  ENDMETHOD.

  METHOD val.
    FIELD-SYMBOLS <lv_val> TYPE any.
    IF iv_field IS INITIAL.
      RETURN.
    ENDIF.
    ASSIGN COMPONENT iv_field OF STRUCTURE is_row TO <lv_val>.
    IF sy-subrc = 0.
      rv_val = |{ <lv_val> }|.
      CONDENSE rv_val.
    ENDIF.
  ENDMETHOD.

  METHOD load_generic.
*   Lê uma tabela cujo nome foi informado na tela e localiza os campos
*   pelo nome ou pelo elemento de dados.
    DATA: lt_fields  TYPE ddfields,
          ls_field   TYPE dfies,
          lr_data    TYPE REF TO data,
          ls_gen     TYPE ty_gen,
          lv_gsart   TYPE fieldname,
          lv_sfhaart TYPE fieldname,
          lv_rantyp  TYPE fieldname,
          lv_sbewart TYPE fieldname,
          lv_skoart  TYPE fieldname,
          lv_direc   TYPE fieldname,
          lv_dft     TYPE fieldname,
          lv_need    TYPE string.
    FIELD-SYMBOLS: <lt_data> TYPE STANDARD TABLE,
                   <ls_row>  TYPE any.

    CLEAR: et_data, ev_ok.
    IF iv_tab IS INITIAL.
      RETURN.
    ENDIF.
    IF lcl_app=>table_exists( iv_tab ) = abap_false.
      RETURN.
    ENDIF.
    lt_fields = lcl_app=>get_fields( iv_tab ).

    lv_gsart   = find_field( it_fields = lt_fields iv_names = 'GSART,SGSART,PRODUCT_TYPE' iv_rolls = 'VVSART,TB_SGSART' ).
    lv_sfhaart = find_field( it_fields = lt_fields iv_names = 'SFHAART' iv_rolls = 'TB_SFHAART' ).
    lv_rantyp  = find_field( it_fields = lt_fields iv_names = 'RANTYP' iv_rolls = 'RANTYP' ).
    lv_sbewart = find_field( it_fields = lt_fields iv_names = 'SBEWART,SFHAZBA' iv_rolls = 'SBEWART,TB_SFHAZBA,VVSBEWART' ).
    lv_skoart  = find_field( it_fields = lt_fields iv_names = 'SKOART' iv_rolls = 'SKOART,TB_SKOART' ).
    lv_dft     = find_field( it_fields = lt_fields iv_names = 'DIS_FLOWTYPE' iv_rolls = 'TPM_DIS_FLOWTYPE' ).
    lv_direc   = find_field( it_fields = lt_fields iv_names = 'SSIGN,DIRECTION,SDIRECTION,SIGN' iv_rolls = 'TB_SSIGN,TPM_DIRECTION,TB_DIRECTION' ).
    IF lv_direc IS INITIAL.
*     Direção não reconhecida pelo nome: campo-chave de 1 caractere que sobrou
      LOOP AT lt_fields INTO ls_field WHERE keyflag = abap_true AND leng = 1.
        IF ls_field-datatype = 'CLNT' OR ls_field-fieldname = lv_rantyp.
          CONTINUE.
        ENDIF.
        lv_direc = ls_field-fieldname.
        EXIT.
      ENDLOOP.
    ENDIF.

*   Campos obrigatórios para este uso
    lv_need = ',' && iv_need && ','.
    IF ( lv_need CS ',GSART,'   AND lv_gsart   IS INITIAL ) OR
       ( lv_need CS ',SFHAART,' AND lv_sfhaart IS INITIAL ) OR
       ( lv_need CS ',SBEWART,' AND lv_sbewart IS INITIAL ) OR
       ( lv_need CS ',SKOART,'  AND lv_skoart  IS INITIAL ) OR
       ( lv_need CS ',DFT,'     AND lv_dft     IS INITIAL ).
      RETURN.
    ENDIF.

    CREATE DATA lr_data TYPE STANDARD TABLE OF (iv_tab).
    ASSIGN lr_data->* TO <lt_data>.
    TRY.
        SELECT * FROM (iv_tab) INTO TABLE <lt_data>.
      CATCH cx_sy_dynamic_osql_error cx_sy_open_sql_db.
        RETURN.
    ENDTRY.

    LOOP AT <lt_data> ASSIGNING <ls_row>.
      CLEAR ls_gen.
      ls_gen-gsart   = val( is_row = <ls_row> iv_field = lv_gsart ).
      ls_gen-sfhaart = val( is_row = <ls_row> iv_field = lv_sfhaart ).
      ls_gen-rantyp  = val( is_row = <ls_row> iv_field = lv_rantyp ).
      ls_gen-sbewart = val( is_row = <ls_row> iv_field = lv_sbewart ).
      ls_gen-skoart  = val( is_row = <ls_row> iv_field = lv_skoart ).
      ls_gen-direc   = val( is_row = <ls_row> iv_field = lv_direc ).
      ls_gen-dft     = val( is_row = <ls_row> iv_field = lv_dft ).
      APPEND ls_gen TO et_data.
    ENDLOOP.
    ev_ok = abap_true.
  ENDMETHOD.

ENDCLASS.

*----------------------------------------------------------------------*
INITIALIZATION.
  gv_tit1 = 'Filtros (aplicados quando a tabela tem o campo)'.
  %_s_gsart_%_app_%-text = 'Tipo de produto'.
  %_s_bukrs_%_app_%-text = 'Empresa'.
  %_s_varea_%_app_%-text = 'Área de avaliação'.
  %_p_spras_%_app_%-text = 'Idioma das descrições'.
  %_p_max_%_app_%-text   = 'Máximo de linhas por lista'.
  gv_tit2 = 'Modo de exibição'.
  %_p_relac_%_app_%-text = 'Relação por tipo de produto'.
  %_p_etapa_%_app_%-text = 'Caminho por etapas (drill-down)'.
  gv_tit3 = 'Tabelas da Relação ainda não confirmadas'.
  %_p_tmovt_%_app_%-text = 'Movimentos por transação'.
  %_p_tcont_%_app_%-text = 'Condições por transação'.
  %_p_tassg_%_app_%-text = 'Movimento+direção -> atualiz.'.
  %_p_ficha_%_app_%-text = 'Ficha do tipo de produto (uma tela)'.

AT SELECTION-SCREEN ON VALUE-REQUEST FOR s_gsart-low.
  lcl_app=>f4_show( iv_kind = 'P' iv_dynfield = 'S_GSART-LOW' ).

AT SELECTION-SCREEN ON VALUE-REQUEST FOR s_gsart-high.
  lcl_app=>f4_show( iv_kind = 'P' iv_dynfield = 'S_GSART-HIGH' ).

AT SELECTION-SCREEN ON VALUE-REQUEST FOR s_bukrs-low.
  lcl_app=>f4_show( iv_kind = 'B' iv_dynfield = 'S_BUKRS-LOW' ).

AT SELECTION-SCREEN ON VALUE-REQUEST FOR s_bukrs-high.
  lcl_app=>f4_show( iv_kind = 'B' iv_dynfield = 'S_BUKRS-HIGH' ).

AT SELECTION-SCREEN ON VALUE-REQUEST FOR s_varea-low.
  lcl_app=>f4_show( iv_kind = 'V' iv_dynfield = 'S_VAREA-LOW' ).

AT SELECTION-SCREEN ON VALUE-REQUEST FOR s_varea-high.
  lcl_app=>f4_show( iv_kind = 'V' iv_dynfield = 'S_VAREA-HIGH' ).

AT SELECTION-SCREEN.
* Só aceita valores que existem no sistema
  gv_bad = lcl_app=>check_range( iv_kind = 'P' it_range = s_gsart[] ).
  IF gv_bad IS NOT INITIAL.
    gv_msg = |Tipo de produto { gv_bad } não existe neste sistema|.
    MESSAGE gv_msg TYPE 'E'.
  ENDIF.
  gv_bad = lcl_app=>check_range( iv_kind = 'B' it_range = s_bukrs[] ).
  IF gv_bad IS NOT INITIAL.
    gv_msg = |Empresa { gv_bad } não existe neste sistema|.
    MESSAGE gv_msg TYPE 'E'.
  ENDIF.
  gv_bad = lcl_app=>check_range( iv_kind = 'V' it_range = s_varea[] ).
  IF gv_bad IS NOT INITIAL.
    gv_msg = |Área de avaliação { gv_bad } não existe neste sistema|.
    MESSAGE gv_msg TYPE 'E'.
  ENDIF.

START-OF-SELECTION.
  IF p_relac = abap_true.
    lcl_rel=>run( ).
  ELSE.
    lcl_app=>run( ).
  ENDIF.
