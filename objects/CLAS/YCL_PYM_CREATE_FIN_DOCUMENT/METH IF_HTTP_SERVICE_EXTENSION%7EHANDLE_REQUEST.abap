  METHOD if_http_service_extension~handle_request.
    TYPES : BEGIN OF ty_currencyamount,
              currencyrole           TYPE string,
              journalentryitemamount TYPE ypym_e_wrbtr,
              currency               TYPE waers,
              taxamount              TYPE ypym_e_wrbtr,
              taxbaseamount          TYPE ypym_e_wrbtr,
            END OF ty_currencyamount.
    TYPES tt_currencyamount TYPE TABLE OF ty_currencyamount WITH EMPTY KEY.
    TYPES : BEGIN OF ty_glitem,
              glaccountlineitem             TYPE string,
              glaccount                     TYPE saknr,
              assignmentreference           TYPE dzuonr,
              reference1idbybusinesspartner TYPE xref1,
              reference2idbybusinesspartner TYPE xref2,
              reference3idbybusinesspartner TYPE xref3,
              costcenter                    TYPE kostl,
              orderid                       TYPE aufnr,
              documentitemtext              TYPE sgtxt,
              specialglcode                 TYPE ypym_e_umskz,
              taxcode                       TYPE mwskz,
              profitcenter                  TYPE prctr,
              _currencyamount               TYPE tt_currencyamount,
            END OF ty_glitem,
            BEGIN OF ty_apitems, "lifnr
              glaccountlineitem             TYPE string,
              supplier                      TYPE lifnr,
              glaccount                     TYPE hkont,
              paymentmethod                 TYPE dzlsch,
              paymentterms                  TYPE dzterm,
              assignmentreference           TYPE dzuonr,
              profitcenter                  TYPE prctr,
              creditcontrolarea             TYPE kkber,
              reference1idbybusinesspartner TYPE xref1,
              reference2idbybusinesspartner TYPE xref2,
              reference3idbybusinesspartner TYPE xref3,
              documentitemtext              TYPE sgtxt,
              specialglcode                 TYPE ypym_e_umskz,
              _currencyamount               TYPE tt_currencyamount,
            END OF ty_apitems.
    TYPES : BEGIN OF ty_local_time_info,
              timestamp TYPE timestamp,
              date      TYPE d,
              time      TYPE t,
            END OF ty_local_time_info.
    DATA ls_local_time_info TYPE ty_local_time_info.
    DATA lt_je             TYPE TABLE FOR ACTION IMPORT i_journalentrytp~post.
    DATA lt_glitem         TYPE TABLE OF ty_glitem.
    DATA lt_apitem         TYPE TABLE OF ty_apitems.
    DATA lv_glaccountlineitem TYPE n LENGTH 3.
    DATA lv_paymentamount TYPE ypym_e_paymentamount.
    DATA lv_partial TYPE abap_bool.
    DATA lt_items_for_clearing TYPE ypym_tt_payment_save_doc_item.
    DATA: lv_distributed_amount TYPE ypym_e_paymentamount,
          lv_remaining_amount   TYPE ypym_e_paymentamount,
          lv_amount             TYPE ypym_e_paymentamount,
          lv_profitcenter_count TYPE int2,
          lv_profitcenter_index TYPE int2.
    DATA(lv_request_body) = request->get_text( ).
    DATA(lv_get_method) = request->get_method( ).
    /ui2/cl_json=>deserialize( EXPORTING json = lv_request_body CHANGING data = ms_request ).

    LOOP AT ms_request-items INTO DATA(ls_item) WHERE paymentstatus <> '01'.
      EXIT.
    ENDLOOP.
    IF sy-subrc = 0.
      MESSAGE ID 'YPYM_MESSAGES' TYPE 'E' NUMBER 009 INTO DATA(lv_message).
      APPEND VALUE #( messagetype = 'E' message = lv_message ) TO ms_response-messages.
    ENDIF.
    IF ms_response-messages IS INITIAL.
      SELECT SINGLE value FROM ypym_t_parameter WHERE parametername = 'SUPPLIER'
                                                  AND parameterkey = 'CLEARING_DOCUMENT_TYPE'
      INTO @mv_clearingdocumenttype.
      SELECT SINGLE value FROM ypym_t_parameter WHERE parametername = 'SUPPLIER'
                                                  AND parameterkey = 'PAYMENT_DOCUMENT_TYPE'
      INTO @mv_paymentdocumenttype.
      SELECT SINGLE value FROM ypym_t_parameter WHERE parametername = 'ACCOUNTING_DOCUMENT'
                                                 AND parameterkey = 'PROFIT_CENTER'
      INTO @mv_profit_center.
      IF mv_profit_center = abap_true.
        SELECT jeitem~companycode,
               jeitem~accountingdocument,
               jeitem~accountingdocumentitem,
               jeitem~fiscalyear,
               jeitem~supplier,
               jeitem~profitcenter,
               jeitem~amountintransactioncurrency
        FROM @ms_request-items AS items INNER JOIN i_journalentryitem AS jeitem ON jeitem~companycode = items~companycode
                                                                               AND jeitem~accountingdocument = items~accountingdocument
                                                                               AND jeitem~fiscalyear = items~fiscalyear
                                                                               AND jeitem~supplier = items~supplier
        WHERE jeitem~sourceledger = '0L'
          AND jeitem~ledger = '0L'
          AND jeitem~financialaccounttype = 'K'
        INTO CORRESPONDING FIELDS OF TABLE @mt_profitcenter.
*ÖDK lı belgeler I_journalentryitem dan gelmiyordu o yüzden onlar okunuyor.
        SELECT opitem~companycode,
               opitem~accountingdocument,
               opitem~accountingdocumentitem,
               opitem~fiscalyear,
               opitem~supplier,
               opitem~profitcenter,
               opitem~amountintransactioncurrency,
               'X' AS bsegline,
               opitem~glaccount
          FROM @ms_request-items AS items
          INNER JOIN i_operationalacctgdocitem AS opitem
            ON opitem~companycode        = items~companycode
           AND opitem~accountingdocument = items~accountingdocument
           AND opitem~fiscalyear         = items~fiscalyear
           AND opitem~supplier           = items~supplier
         WHERE opitem~financialaccounttype = 'K'
           AND NOT EXISTS (
               SELECT *
                 FROM i_journalentryitem AS jeitem
                WHERE jeitem~companycode        = items~companycode
                  AND jeitem~accountingdocument = items~accountingdocument
                  AND jeitem~fiscalyear         = items~fiscalyear
                  AND jeitem~supplier           = items~supplier
                  AND jeitem~sourceledger       = '0L'
                  AND jeitem~ledger             = '0L'
                  AND jeitem~financialaccounttype = 'K'
           )
         APPENDING CORRESPONDING FIELDS OF TABLE @mt_profitcenter.
      ENDIF.

        GET TIME STAMP FIELD DATA(lv_ts).
        TRY.
            DATA(lv_tz) = cl_abap_context_info=>get_user_time_zone(  ) .
            CONVERT TIME STAMP lv_ts TIME ZONE lv_tz INTO DATE ls_local_time_info-date TIME ls_local_time_info-time.
            CONVERT DATE ls_local_time_info-date TIME ls_local_time_info-time INTO TIME STAMP ls_local_time_info-timestamp TIME ZONE 'UTC'.
          CATCH cx_abap_context_info_error.
        ENDTRY.

      LOOP AT ms_request-items INTO DATA(ls_group) GROUP BY ( supplier            = ls_group-supplier
                                                              supplieriban        = ls_group-supplieriban
                                                              currency            = ls_group-currency
                                                              companyiban         = ls_group-companyiban
                                                              receiptexplanation  = ls_group-receiptexplanation
                                                              paymentdocument     = ls_group-paymentdocument
                                                              paymentdocumentyear = ls_group-paymentdocumentyear ).
        IF ls_group-paymentdocument IS INITIAL.
          CLEAR : lt_je, lt_glitem , lt_apitem.

          APPEND INITIAL LINE TO lt_je ASSIGNING FIELD-SYMBOL(<fs_je>).
          TRY.
              <fs_je>-%cid = to_upper( cl_uuid_factory=>create_system_uuid( )->create_uuid_x16( ) ).
            CATCH cx_uuid_error INTO DATA(lx_error).
              APPEND VALUE #( message = lx_error->get_longtext(  ) messagetype = mc_error ) TO ms_response-messages.
              CONTINUE.
          ENDTRY.

          IF mv_profit_center IS INITIAL.
            CLEAR lv_paymentamount.
            LOOP AT GROUP ls_group INTO DATA(ls_member).
              lv_paymentamount += ls_member-paymentamount.
            ENDLOOP.

            APPEND VALUE #( glaccountlineitem             = |001|
                            glaccount                     = ls_member-glaccount
                            documentitemtext              = ls_member-suppliername
                            _currencyamount = VALUE #( ( currencyrole = '00'
                                                        journalentryitemamount = -1 * abs( lv_paymentamount )
                                                        currency = ls_member-currency  ) )          ) TO lt_glitem.

            APPEND VALUE #( glaccountlineitem             = |002|
                            supplier                      = ls_member-supplier
                            documentitemtext              = cond #( when ls_member-paymentexplanation is initial then 'Havale'
                                                                                                                 else ls_member-paymentexplanation )
                            _currencyamount = VALUE #( ( currencyrole = '00'
                                                       journalentryitemamount = abs( lv_paymentamount )
                                                       currency = ls_member-transactioncurrency  ) ) ) TO lt_apitem.
          ELSE.
            CLEAR mt_profitcenter_coll.
            LOOP AT GROUP ls_group INTO ls_member.
            CLEAR: lv_partial,
                   lv_distributed_amount,
                   lv_profitcenter_index.
              IF ls_member-absoluteamountintransaccrcy <> ls_member-paymentamount. "kısmi ödeme
                lv_partial = abap_true.
                DATA(lv_count) = REDUCE i(
                  INIT count = 0
                  FOR ls_pc IN mt_profitcenter
                  WHERE ( companycode = ls_member-companycode
                      AND accountingdocument = ls_member-accountingdocument
                      AND accountingdocumentitem = ls_member-accountingdocumentitem
                      AND fiscalyear = ls_member-fiscalyear )
                  NEXT count = count + 1 ). "kaç satır olduğu bulunuyor
              ENDIF.
              LOOP AT mt_profitcenter INTO DATA(ls_profitcenter) WHERE companycode = ls_member-companycode
                                                                   AND accountingdocument = ls_member-accountingdocument
                                                                   AND accountingdocumentitem = ls_member-accountingdocumentitem
                                                                   AND fiscalyear = ls_member-fiscalyear.
                IF lv_partial = abap_true.
                  CLEAR lv_amount.
                  lv_profitcenter_index += 1.
                  IF lv_profitcenter_index = lv_count. "yuvarlamadan dolayı kalan tutarı son satıra yedir.
                    lv_amount = ls_member-paymentamount - lv_distributed_amount.

                  ELSE.
                    "Oranlı dağıtım
                    lv_amount = abs( ls_member-paymentamount *
                      ( ls_profitcenter-amountintransactioncurrency /
                        ls_member-absoluteamountintransaccrcy ) ).

                    lv_distributed_amount += lv_amount.

                  ENDIF.

                  COLLECT VALUE ty_profitcenter( profitcenter = ls_profitcenter-profitcenter
                                                 amountintransactioncurrency =  lv_amount
                                               ) INTO mt_profitcenter_coll.
                ELSE.
                  COLLECT VALUE ty_profitcenter( profitcenter = ls_profitcenter-profitcenter
                                                 amountintransactioncurrency = abs( ls_profitcenter-amountintransactioncurrency ) ) INTO mt_profitcenter_coll.
                ENDIF.
              ENDLOOP.
            ENDLOOP.
            lv_glaccountlineitem = '001'.
            LOOP AT mt_profitcenter_coll INTO DATA(ls_profit_coll).
              APPEND VALUE #( glaccountlineitem             = lv_glaccountlineitem
                              glaccount                     = ls_member-glaccount
                              documentitemtext              = ls_member-suppliername
                              profitcenter                  = ls_profit_coll-profitcenter
                              _currencyamount = VALUE #( ( currencyrole = '00'
                                                          journalentryitemamount = -1 * abs( ls_profit_coll-amountintransactioncurrency )
                                                          currency = ls_member-transactioncurrency  ) ) ) TO lt_glitem.
              lv_glaccountlineitem += 1.
            ENDLOOP.
            LOOP AT mt_profitcenter_coll INTO ls_profit_coll.
              APPEND VALUE #( glaccountlineitem             = lv_glaccountlineitem
                              supplier                      = ls_member-supplier
                              documentitemtext              = 'Havale'
                              profitcenter                  = ls_profit_coll-profitcenter
                              _currencyamount = VALUE #( ( currencyrole = '00'
                                                         journalentryitemamount = abs( ls_profit_coll-amountintransactioncurrency )
                                                         currency = ls_member-transactioncurrency  ) ) ) TO lt_apitem.
              lv_glaccountlineitem += 1.
            ENDLOOP.
          ENDIF.
          <fs_je>-%param = VALUE #( companycode                  = ls_member-companycode
                                    documentreferenceid          = ls_member-documentreferenceid
                                    createdbyuser                = sy-uname
                                    businesstransactiontype      = 'RFBU'
                                    accountingdocumenttype       = COND #( WHEN mv_paymentdocumenttype IS INITIAL THEN 'KZ' ELSE mv_paymentdocumenttype )
                                    documentdate                 = ls_local_time_info-date
                                    postingdate                  = ls_local_time_info-date
                                    accountingdocumentheadertext = |Satıcı ödeme kaydı|
                                    taxdeterminationdate         = ls_local_time_info-date
                                    _apitems                     = VALUE #( FOR wa_apitem  IN lt_apitem  ( CORRESPONDING #( wa_apitem  MAPPING _currencyamount = _currencyamount ) ) )
                                    _glitems                     = VALUE #( FOR wa_glitem  IN lt_glitem  ( CORRESPONDING #( wa_glitem  MAPPING _currencyamount = _currencyamount ) ) )
                                  ).

          MODIFY ENTITIES OF i_journalentrytp
           ENTITY journalentry
           EXECUTE post FROM lt_je
           FAILED DATA(ls_failed)
           REPORTED DATA(ls_reported)
           MAPPED DATA(ls_mapped).
          IF ls_failed IS NOT INITIAL.
            ms_response-messages = VALUE #( BASE ms_response-messages FOR wa IN ls_reported-journalentry ( message = wa-%msg->if_message~get_text( ) messagetype = mc_error ) ).
          ELSE.
            COMMIT ENTITIES BEGIN
             RESPONSE OF i_journalentrytp
             FAILED DATA(ls_commit_failed)
             REPORTED DATA(ls_commit_reported).
            COMMIT ENTITIES END.
            IF ls_commit_failed IS INITIAL.
              CLEAR lt_items_for_clearing.
              DATA(lv_paymentdocument) = VALUE #( ls_commit_reported-journalentry[ 1 ]-accountingdocument OPTIONAL ).
              DATA(lv_paymentdocumentyear) = VALUE #( ls_commit_reported-journalentry[ 1 ]-fiscalyear OPTIONAL ).
              LOOP AT ms_request-items ASSIGNING FIELD-SYMBOL(<fs_item>)
                WHERE supplier           = ls_group-supplier
                  AND supplieriban       = ls_group-supplieriban
                  AND currency           = ls_group-currency
                  AND companyiban        = ls_group-companyiban
                  AND receiptexplanation = ls_group-receiptexplanation
                  AND paymentdocument IS INITIAL.
                <fs_item>-paymentdocument = lv_paymentdocument.
                <fs_item>-paymentdocumentyear = lv_paymentdocumentyear.
                APPEND <fs_item> TO lt_items_for_clearing.
              ENDLOOP.
              create_clearing_document_multi(
                EXPORTING
                  it_item               = lt_items_for_clearing
                IMPORTING
                  ev_accountingdocument = DATA(lv_clearingdocument)
                  ev_fiscalyear         = DATA(lv_clearingdocumentyear) ).

              IF lv_paymentdocument IS NOT INITIAL.
                MESSAGE ID 'YPYM_MESSAGES' TYPE 'S' NUMBER 010 WITH lv_paymentdocument
                                                                    lv_paymentdocumentyear
                                                                    INTO lv_message.
                APPEND VALUE #( messagetype = 'S' message = lv_message ) TO ms_response-messages.
                CLEAR lv_message.
              ENDIF.
              IF lv_clearingdocument IS NOT INITIAL.
                MESSAGE ID 'YPYM_MESSAGES' TYPE 'S' NUMBER 010 WITH lv_clearingdocument
                                                                    lv_clearingdocumentyear
                                                                    INTO lv_message.
                APPEND VALUE #( messagetype = 'S' message = lv_message ) TO ms_response-messages.
                CLEAR lv_message.
              ENDIF.
              UPDATE ypym_t_payment
                SET paymentdocument = @lv_paymentdocument,
                    paymentdocumentyear = @lv_paymentdocumentyear,
                    clearingdocument = @lv_clearingdocument,
                    clearingdocumentyear = @lv_clearingdocumentyear
              WHERE supplier = @ls_group-supplier
                AND supplieriban = @ls_group-supplieriban
                AND currency = @ls_group-currency
                AND receiptexplanation = @ls_group-receiptexplanation
                AND paymentdocument IS INITIAL.
            ELSE.
              ms_response-messages = VALUE #( BASE ms_response-messages FOR wa_commit IN ls_commit_reported-journalentry ( message = wa_commit-%msg->if_message~get_text( ) messagetype = mc_error ) ).
            ENDIF.
          ENDIF.
          CLEAR : lt_je, lt_glitem , lt_apitem ,  ls_failed , ls_reported , ls_commit_failed , ls_commit_reported ,
                  lv_paymentdocument , lv_paymentdocumentyear , lv_clearingdocument , lv_clearingdocumentyear.
        ELSEIF ls_member-clearingdocument IS INITIAL.
          CLEAR lt_items_for_clearing.
          LOOP AT ms_request-items ASSIGNING <fs_item>
            WHERE supplier           = ls_group-supplier
              AND supplieriban       = ls_group-supplieriban
              AND currency           = ls_group-currency
              AND companyiban        = ls_group-companyiban
              AND receiptexplanation = ls_group-receiptexplanation
              AND paymentdocument    = ls_group-paymentdocument
              AND paymentdocumentyear = ls_group-paymentdocumentyear.
            APPEND <fs_item> TO lt_items_for_clearing.
          ENDLOOP.
          create_clearing_document_multi(
            EXPORTING
              it_item               = lt_items_for_clearing
            IMPORTING
              ev_accountingdocument = lv_clearingdocument
              ev_fiscalyear         = lv_clearingdocumentyear ).

          IF lv_clearingdocument IS INITIAL.
            MESSAGE ID 'YPYM_MESSAGES' TYPE 'E' NUMBER 012 INTO lv_message.
            APPEND VALUE #( messagetype = 'E' message = lv_message ) TO ms_response-messages.
          ELSE.
            MESSAGE ID 'YPYM_MESSAGES' TYPE 'S' NUMBER 010 WITH lv_clearingdocument
                                                                lv_clearingdocumentyear
                                                                INTO lv_message.
            APPEND VALUE #( messagetype = 'S' message = lv_message ) TO ms_response-messages.
            LOOP AT ms_request-items ASSIGNING <fs_item>
              WHERE supplier           = ls_group-supplier
                AND supplieriban       = ls_group-supplieriban
                AND currency           = ls_group-currency
                AND companyiban        = ls_group-companyiban
                AND receiptexplanation = ls_group-receiptexplanation
                AND paymentdocument    = ls_group-paymentdocument
                AND paymentdocumentyear = ls_group-paymentdocumentyear.
              <fs_item>-clearingdocument = lv_clearingdocument.
              <fs_item>-clearingdocumentyear = lv_clearingdocumentyear.
            ENDLOOP.
            UPDATE ypym_t_payment
              SET clearingdocument = @lv_clearingdocument,
                  clearingdocumentyear = @lv_clearingdocumentyear
            WHERE supplier = @ls_group-supplier
              AND supplieriban = @ls_group-supplieriban
              AND currency = @ls_group-currency
              AND receiptexplanation = @ls_group-receiptexplanation
              AND paymentdocument = @ls_group-paymentdocument
              AND paymentdocumentyear = @ls_group-paymentdocumentyear.
            CLEAR: lv_clearingdocument , lv_clearingdocumentyear.
          ENDIF.
        ENDIF.
      ENDLOOP.

**********************************************************************
***      LOOP AT ms_request-items ASSIGNING FIELD-SYMBOL(<ls_item>).
***        IF <ls_item>-paymentdocument IS INITIAL.
***          APPEND INITIAL LINE TO lt_je ASSIGNING FIELD-SYMBOL(<fs_je>).
***          TRY.
***              <fs_je>-%cid = to_upper( cl_uuid_factory=>create_system_uuid( )->create_uuid_x16( ) ).
***              IF mv_profit_center = abap_true.
***                lv_glaccountlineitem = '001'.
***                LOOP AT mt_profitcenter INTO DATA(ls_profitcenter) WHERE companycode = <ls_item>-companycode
***                                                                     AND accountingdocument = <ls_item>-accountingdocument
***                                                                     AND fiscalyear = <ls_item>-fiscalyear
***                                                                     AND supplier = <ls_item>-supplier.
***                  APPEND VALUE #( glaccountlineitem             = lv_glaccountlineitem
***                                  glaccount                     = <ls_item>-glaccount
***                                  documentitemtext              = <ls_item>-suppliername
***                                  profitcenter                  = ls_profitcenter-profitcenter
***                                  _currencyamount = VALUE #( ( currencyrole = '00'
***                                                              journalentryitemamount = -1 * abs( ls_profitcenter-amountintransactioncurrency )
***                                                              currency = <ls_item>-transactioncurrency  ) )          ) TO lt_glitem.
***                  lv_glaccountlineitem += 1.
***                ENDLOOP.
***                LOOP AT mt_profitcenter INTO ls_profitcenter WHERE companycode = <ls_item>-companycode
***                                                               AND accountingdocument = <ls_item>-accountingdocument
***                                                               AND fiscalyear = <ls_item>-fiscalyear
***                                                               AND supplier = <ls_item>-supplier.
***                  IF ls_profitcenter-bsegline IS INITIAL.
***                    APPEND VALUE #( glaccountlineitem             = lv_glaccountlineitem
***                                    supplier                      = <ls_item>-supplier
***                                    documentitemtext              = 'Havale'
***                                    profitcenter                  = ls_profitcenter-profitcenter
***                                    _currencyamount = VALUE #( ( currencyrole = '00'
***                                                               journalentryitemamount = abs( ls_profitcenter-amountintransactioncurrency )
***                                                               currency = <ls_item>-transactioncurrency  ) ) ) TO lt_apitem.
***                  ELSE.
***                    APPEND VALUE #( glaccountlineitem             = lv_glaccountlineitem
***                                    glaccount                     = ls_profitcenter-glaccount
***                                    documentitemtext              = <ls_item>-suppliername
***                                    profitcenter                  = ls_profitcenter-profitcenter
***                                    _currencyamount = VALUE #( ( currencyrole = '00'
***                                                                journalentryitemamount = abs( ls_profitcenter-amountintransactioncurrency )
***                                                                currency = <ls_item>-transactioncurrency  ) )          ) TO lt_glitem.
***                  ENDIF.
***                  lv_glaccountlineitem += 1.
***                ENDLOOP.
***              ELSE.
***                APPEND VALUE #( glaccountlineitem             = |001|
***                                glaccount                     = <ls_item>-glaccount
***                                documentitemtext              = <ls_item>-suppliername
***                                _currencyamount = VALUE #( ( currencyrole = '00'
***                                                            journalentryitemamount = -1 * abs( <ls_item>-paymentamount )
***                                                            currency = <ls_item>-transactioncurrency  ) )          ) TO lt_glitem.
***
***                APPEND VALUE #( glaccountlineitem             = |002|
***                                supplier                      = <ls_item>-supplier
***                                documentitemtext              = 'Havale'
***                                _currencyamount = VALUE #( ( currencyrole = '00'
***                                                           journalentryitemamount = abs( <ls_item>-paymentamount )
***                                                           currency = <ls_item>-transactioncurrency  ) ) ) TO lt_apitem.
***              ENDIF.
***              <fs_je>-%param = VALUE #( companycode                  = <ls_item>-companycode
***                                        documentreferenceid          = <ls_item>-documentreferenceid
***                                        createdbyuser                = sy-uname
***                                        businesstransactiontype      = 'RFBU'
***                                        accountingdocumenttype       = COND #( WHEN mv_paymentdocumenttype IS INITIAL THEN 'KZ' ELSE mv_paymentdocumenttype )
***                                        documentdate                 = cl_abap_context_info=>get_system_date( )
***                                        postingdate                  = cl_abap_context_info=>get_system_date( )
***                                        accountingdocumentheadertext = |{ <ls_item>-paymentnumber ALPHA = OUT } satıcı ödeme kaydı|
***                                        taxdeterminationdate         = cl_abap_context_info=>get_system_date( )
***                                        _apitems                     = VALUE #( FOR wa_apitem  IN lt_apitem  ( CORRESPONDING #( wa_apitem  MAPPING _currencyamount = _currencyamount ) ) )
***                                        _glitems                     = VALUE #( FOR wa_glitem  IN lt_glitem  ( CORRESPONDING #( wa_glitem  MAPPING _currencyamount = _currencyamount ) ) )
***                                      ).
***
***              MODIFY ENTITIES OF i_journalentrytp
***               ENTITY journalentry
***               EXECUTE post FROM lt_je
***               FAILED DATA(ls_failed)
***               REPORTED DATA(ls_reported)
***               MAPPED DATA(ls_mapped).
***              IF ls_failed IS NOT INITIAL.
***                ms_response-messages = VALUE #( BASE ms_response-messages FOR wa IN ls_reported-journalentry ( message = wa-%msg->if_message~get_text( ) messagetype = mc_error ) ).
***              ELSE.
***                COMMIT ENTITIES BEGIN
***                 RESPONSE OF i_journalentrytp
***                 FAILED DATA(ls_commit_failed)
***                 REPORTED DATA(ls_commit_reported).
***                COMMIT ENTITIES END.
***                IF ls_commit_failed IS INITIAL.
***                  <ls_item>-paymentdocument = VALUE #( ls_commit_reported-journalentry[ 1 ]-accountingdocument OPTIONAL ).
***                  <ls_item>-paymentdocumentyear = VALUE #( ls_commit_reported-journalentry[ 1 ]-fiscalyear OPTIONAL ).
***                  create_clearing_document(
***                    EXPORTING
***                      is_item               = <ls_item>
***                    IMPORTING
***                      ev_accountingdocument = <ls_item>-clearingdocument
***                      ev_fiscalyear         = <ls_item>-clearingdocumentyear
***                  ).
***                  IF <ls_item>-paymentdocument IS NOT INITIAL.
***                    MESSAGE ID 'YPYM_MESSAGES' TYPE 'S' NUMBER 010 WITH <ls_item>-paymentdocument
***                                                                        <ls_item>-paymentdocumentyear
***                                                                        INTO lv_message.
***                    APPEND VALUE #( messagetype = 'S' message = lv_message ) TO ms_response-messages.
***                    CLEAR lv_message.
***                  ENDIF.
***                  IF <ls_item>-clearingdocument IS NOT INITIAL.
***                    MESSAGE ID 'YPYM_MESSAGES' TYPE 'S' NUMBER 010 WITH <ls_item>-clearingdocument
***                                                                        <ls_item>-clearingdocumentyear
***                                                                        INTO lv_message.
***                    APPEND VALUE #( messagetype = 'S' message = lv_message ) TO ms_response-messages.
***                    CLEAR lv_message.
***                  ENDIF.
***                  UPDATE ypym_t_payment
***                    SET paymentdocument = @<ls_item>-paymentdocument,
***                        paymentdocumentyear = @<ls_item>-paymentdocumentyear,
***                        clearingdocument = @<ls_item>-clearingdocument,
***                        clearingdocumentyear = @<ls_item>-clearingdocumentyear
***                  WHERE paymentnumber = @<ls_item>-paymentnumber
***                    AND accountingdocument = @<ls_item>-accountingdocument
***                    AND fiscalyear = @<ls_item>-fiscalyear
***                    AND accountingdocumentitem = @<ls_item>-accountingdocumentitem.
***                ELSE.
***                  ms_response-messages = VALUE #( BASE ms_response-messages FOR wa_commit IN ls_commit_reported-journalentry ( message = wa_commit-%msg->if_message~get_text( ) messagetype = mc_error ) ).
***                ENDIF.
***              ENDIF.
***
***
***              CLEAR : lt_je, lt_glitem , lt_apitem ,  ls_failed , ls_reported , ls_commit_failed , ls_commit_reported.
***            CATCH cx_uuid_error INTO DATA(lx_error).
***              APPEND VALUE #( message = lx_error->get_longtext(  ) messagetype = mc_error ) TO ms_response-messages.
***          ENDTRY.
***        ELSEIF <ls_item>-clearingdocument IS INITIAL.
***          create_clearing_document(
***            EXPORTING
***              is_item               = <ls_item>
***            IMPORTING
***              ev_accountingdocument = <ls_item>-clearingdocument
***              ev_fiscalyear         = <ls_item>-clearingdocumentyear
***          ).
***          IF <ls_item>-clearingdocument IS INITIAL.
***            MESSAGE ID 'YPYM_MESSAGES' TYPE 'E' NUMBER 012 INTO lv_message.
***            APPEND VALUE #( messagetype = 'E' message = lv_message ) TO ms_response-messages.
***          ELSE.
***            MESSAGE ID 'YPYM_MESSAGES' TYPE 'S' NUMBER 010 WITH <ls_item>-clearingdocument
***                                                                <ls_item>-clearingdocumentyear
***                                                                INTO lv_message.
***            APPEND VALUE #( messagetype = 'S' message = lv_message ) TO ms_response-messages.
***            UPDATE ypym_t_payment
***              SET clearingdocument = @<ls_item>-clearingdocument,
***                  clearingdocumentyear = @<ls_item>-clearingdocumentyear
***            WHERE paymentnumber = @<ls_item>-paymentnumber
***              AND accountingdocument = @<ls_item>-accountingdocument
***              AND fiscalyear = @<ls_item>-fiscalyear
***              AND accountingdocumentitem = @<ls_item>-accountingdocumentitem.
***          ENDIF.
***        ELSE.
***          MESSAGE ID 'YPYM_MESSAGES' TYPE 'E' NUMBER 013 INTO lv_message.
***          APPEND VALUE #( messagetype = 'E' message = lv_message ) TO ms_response-messages.
***        ENDIF.
***      ENDLOOP.
    ENDIF.

    DATA(lv_response_body) = /ui2/cl_json=>serialize( EXPORTING data = ms_response ).
    response->set_text( lv_response_body ).
    response->set_header_field( i_name = mc_header_content i_value = mc_content_type ).

  ENDMETHOD.