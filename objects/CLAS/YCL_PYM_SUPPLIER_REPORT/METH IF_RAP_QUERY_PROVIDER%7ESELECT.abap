  METHOD if_rap_query_provider~select.
    DATA lt_data TYPE TABLE OF yi_pym_ddl_supplier_rep.
    DATA lt_paged TYPE TABLE OF yi_pym_ddl_supplier_rep.
    DATA lt_paymentnumber       TYPE RANGE OF ypym_e_paymentnumber.
*    DATA lt_accountingdocument  TYPE RANGE OF belnr_d.
*    DATA lt_fiscalyear          TYPE RANGE OF gjahr.
    DATA lt_supplier            TYPE RANGE OF lifnr.
    DATA lt_companycode         TYPE RANGE OF bukrs.
    DATA lt_approvementstatus   TYPE RANGE OF ypym_e_approvementstatus.
    DATA lt_paymentstatus       TYPE RANGE OF ypym_e_paymentstatus.
    DATA lt_bankfilestatus      TYPE RANGE OF ypym_e_bankfilestatus.
    DATA lt_glaccount           TYPE RANGE OF hkont.
    TRY.
        DATA(lt_filter) = io_request->get_filter( )->get_as_ranges( ).
        LOOP AT lt_filter INTO DATA(ls_filter).
          CASE ls_filter-name.
            WHEN 'PAYMENTNUMBER'.
              lt_paymentnumber = CORRESPONDING #( ls_filter-range ).
*            WHEN 'ACCOUNTINGDOCUMENT'.
*              lt_accountingdocument = CORRESPONDING #( ls_filter-range ).
*            WHEN 'FISCALYEAR'.
*              lt_fiscalyear = CORRESPONDING #( ls_filter-range ).
            WHEN 'SUPPLIER'.
              lt_supplier = CORRESPONDING #( ls_filter-range ).
            WHEN 'COMPANYCODE'.
              lt_companycode = CORRESPONDING #( ls_filter-range ).
            WHEN 'APPROVEMENTSTATUS'.
              lt_approvementstatus = CORRESPONDING #( ls_filter-range ).
            WHEN 'PAYMENTSTATUS'.
              lt_paymentstatus = CORRESPONDING #( ls_filter-range ).
            WHEN 'BANKFILESTATUS'.
              lt_bankfilestatus = CORRESPONDING #( ls_filter-range ).
            WHEN 'GLACCOUNT'.
              lt_glaccount = CORRESPONDING #( ls_filter-range ).
          ENDCASE.
        ENDLOOP.
      CATCH cx_rap_query_filter_no_range.
    ENDTRY.
    SELECT paymentnumber,
           accountingdocument,
           fiscalyear,
           accountingdocumentitem,
           paymentdate,
           supplier,
           companycode,
           amountintransactioncurrency,
           transactioncurrency,
           amountincompanycodecurrency,
           companycodecurrency,
           paymentamount,
           currency,
           supplieriban,
           companybankcode,
           companyaccountcode,
           companyiban,
           companybankinternalid,
           companybankaccount,
           glaccount,
           paymentrequestdate,
           approvementstatus,
           app_text~text AS approvementstatus_tx,
           bankfilestatus,
           bnk_text~text AS bankfilestatus_tx,
           paymentstatus,
           pay_text~text AS paymentstatus_tx,
           paymentdocument,
           paymentdocumentyear,
           clearingdocument,
           clearingdocumentyear
    FROM ypym_t_payment AS payment
    LEFT OUTER JOIN ddcds_customer_domain_value_t( p_domain_name = 'YPYM_D_PAYMENTSTATUS' ) AS pay_text
    ON pay_text~value_low = payment~paymentstatus
    AND pay_text~language = @sy-langu
    LEFT OUTER JOIN ddcds_customer_domain_value_t( p_domain_name = 'YPYM_D_APPROVEMENTSTATUS' ) AS app_text
    ON app_text~value_low = payment~approvementstatus
    AND app_text~language = @sy-langu
    LEFT OUTER JOIN ddcds_customer_domain_value_t( p_domain_name = 'YPYM_D_BANKFILESTATUS' ) AS bnk_text
    ON bnk_text~value_low = payment~bankfilestatus
    AND bnk_text~language = @sy-langu
    WHERE payment~paymentnumber      IN @lt_paymentnumber
*      AND payment~accountingdocument IN @lt_accountingdocument
*      AND payment~fiscalyear         IN @lt_fiscalyear
      AND payment~supplier           IN @lt_supplier
      AND payment~companycode        IN @lt_companycode
      AND payment~approvementstatus  IN @lt_approvementstatus
      AND payment~bankfilestatus     IN @lt_bankfilestatus
      AND payment~paymentstatus      IN @lt_paymentstatus
      AND payment~glaccount          IN @lt_glaccount
    INTO CORRESPONDING FIELDS OF TABLE @lt_data.
    IF sy-subrc = 0.
      DATA(lt_find_clearing) = lt_data.
      DELETE lt_find_clearing WHERE ( paymentdocument IS NOT INITIAL AND clearingdocument IS NOT INITIAL ) OR paymentdocument IS INITIAL.
      IF lt_find_clearing IS NOT INITIAL.
        SELECT jeitem~companycode ,
               jeitem~accountingdocument,
               jeitem~fiscalyear,
               jeitem~clearingjournalentry,
               jeitem~clearingjournalentryfiscalyear
          FROM @lt_find_clearing AS itab INNER JOIN i_journalentryitem AS jeitem ON jeitem~companycode = itab~companycode
                                                                                AND jeitem~accountingdocument = itab~paymentdocument
                                                                                AND jeitem~fiscalyear = itab~paymentdocumentyear
                                                                                AND jeitem~sourceledger = '0L'
                                                                                AND jeitem~ledger = '0L'
                                                                                AND jeitem~financialaccounttype = 'K'
                                                                                AND jeitem~clearingjournalentry IS NOT INITIAL
        ORDER BY jeitem~companycode ,
               jeitem~accountingdocument,
               jeitem~fiscalyear
        INTO TABLE @DATA(lt_clearingdocument).
        IF sy-subrc = 0.
          LOOP AT lt_data ASSIGNING FIELD-SYMBOL(<ls_data>) WHERE paymentdocument IS NOT INITIAL
                                                              AND clearingdocument IS INITIAL.
            READ TABLE lt_clearingdocument INTO DATA(ls_clearingdocument) WITH KEY companycode = <ls_data>-companycode
                                                                                   accountingdocument = <ls_data>-paymentdocument
                                                                                   fiscalyear = <ls_data>-paymentdocumentyear BINARY SEARCH.
            IF sy-subrc = 0.
              <ls_data>-clearingdocument = ls_clearingdocument-clearingjournalentry.
              <ls_data>-clearingdocumentyear = ls_clearingdocument-clearingjournalentryfiscalyear.
            ENDIF.
          ENDLOOP.
        ENDIF.
      ENDIF.
      DATA(lo_paging) = io_request->get_paging( ).
      DATA(lv_top)  = lo_paging->get_page_size( ).
      DATA(lv_skip) = lo_paging->get_offset( ).
      lt_paged = lt_data.
      IF lv_skip > 0.
        DELETE lt_paged FROM 1 TO lv_skip.
      ENDIF.
      IF lv_top > 0 AND lv_top < lines( lt_paged ).
        DELETE lt_paged FROM lv_top + 1 TO lines( lt_paged ).
      ENDIF.
      io_response->set_data( it_data = lt_paged ).
      IF io_request->is_total_numb_of_rec_requested(  ).
        io_response->set_total_number_of_records( lines( lt_paged ) ).
      ENDIF.
    ENDIF.
  ENDMETHOD.