  METHOD if_http_service_extension~handle_request.
    TYPES : BEGIN OF ty_local_time_info,
              timestamp TYPE timestamp,
              date      TYPE d,
              time      TYPE t,
            END OF ty_local_time_info.
    DATA lt_payment_items TYPE ypym_tt_printout_payment_item.
    DATA lv_total_amount TYPE ypym_e_paymentamount.
    DATA lv_companycode TYPE bukrs.
    DATA lv_companyiban TYPE iban.
    DATA lv_bankbranch TYPE brnch.
    DATA lv_bankinternalid TYPE bankk.
    DATA ls_local_time_info TYPE ty_local_time_info.

    DATA(lv_request_body) = request->get_text( ).
    DATA(lv_get_method) = request->get_method( ).
    /ui2/cl_json=>deserialize( EXPORTING json = lv_request_body CHANGING data = ms_request ).

    IF ms_request-supplier IS NOT INITIAL.
      lv_companycode = VALUE #( ms_request-supplier[ 1 ]-companycode OPTIONAL ).
      lv_companyiban = VALUE #( ms_request-supplier[ 1 ]-companyiban OPTIONAL ).
      lv_bankinternalid = VALUE #( ms_request-supplier[ 1 ]-companybankinternalid OPTIONAL ).
*      lt_payment_items = VALUE #( FOR wa_supplier IN ms_request-supplier ( bpname             = wa_supplier-suppliername
*                                                                           bpiban             = wa_supplier-supplieriban
*                                                                           paymentamount      = wa_supplier-paymentamount
*                                                                           currency           = wa_supplier-currency
*                                                                           receiptexplanation = wa_supplier-receiptexplanation ) ).
      LOOP AT ms_request-supplier INTO DATA(wa_supplier).
        COLLECT VALUE ypym_s_printout_payment_item(
          bpname             = wa_supplier-suppliername
          bpiban             = wa_supplier-supplieriban
          paymentamount      = wa_supplier-paymentamount
          currency           = wa_supplier-currency
          receiptexplanation = wa_supplier-receiptexplanation
        ) INTO lt_payment_items.
      ENDLOOP.
    ELSEIF ms_request-customer IS NOT INITIAL.
      lv_companycode = VALUE #( ms_request-customer[ 1 ]-companycode OPTIONAL ).
      lv_companyiban = VALUE #( ms_request-customer[ 1 ]-companyiban OPTIONAL ).
      lv_bankinternalid = VALUE #( ms_request-customer[ 1 ]-companybankinternalid OPTIONAL ).
*      lt_payment_items = VALUE #( FOR wa_customer IN ms_request-customer ( bpname             = wa_customer-customername
*                                                                           bpiban             = wa_customer-customeriban
*                                                                           paymentamount      = wa_customer-paymentamount
*                                                                           currency           = wa_customer-currency
*                                                                           receiptexplanation = wa_customer-receiptexplanation ) ).
      LOOP AT ms_request-customer INTO DATA(wa_customer).
        COLLECT VALUE ypym_s_printout_payment_item(
          bpname             = wa_customer-customername
          bpiban             = wa_customer-customeriban
          paymentamount      = wa_customer-paymentamount
          currency           = wa_customer-currency
          receiptexplanation = wa_customer-receiptexplanation
        ) INTO lt_payment_items.
      ENDLOOP.
    ELSEIF ms_request-downpay IS NOT INITIAL.
      lv_companycode = VALUE #( ms_request-downpay[ 1 ]-companycode OPTIONAL ).
      lv_companyiban = VALUE #( ms_request-downpay[ 1 ]-companyiban OPTIONAL ).
      lv_bankinternalid = VALUE #( ms_request-downpay[ 1 ]-companybankinternalid OPTIONAL ).
*      lt_payment_items = VALUE #( FOR wa_downpay IN ms_request-downpay ( bpname             = wa_downpay-suppliername
*                                                                         bpiban             = wa_downpay-supplieriban
*                                                                         paymentamount      = wa_downpay-paymentamount
*                                                                         currency           = wa_downpay-currency
*                                                                         receiptexplanation = wa_downpay-receiptexplanation ) ).
      LOOP AT ms_request-downpay INTO DATA(wa_downpay).
        COLLECT VALUE ypym_s_printout_payment_item(
          bpname             = wa_downpay-suppliername
          bpiban             = wa_downpay-supplieriban
          paymentamount      = wa_downpay-paymentamount
          currency           = wa_downpay-currency
          receiptexplanation = wa_downpay-receiptexplanation
        ) INTO lt_payment_items.
      ENDLOOP.
    ELSE.
      APPEND VALUE #( messagetype = 'E' message = 'Ödeme satırı bulunamadı.' ) TO ms_response-messages.
    ENDIF.


    IF ms_response-messages IS INITIAL.
      TRY.
          SELECT SINGLE *
            FROM yi_pym_printout_company_info
            WHERE companycode = @lv_companycode
            INTO @DATA(ls_company_info).

          LOOP AT lt_payment_items ASSIGNING FIELD-SYMBOL(<ls_payment_item>).
            <ls_payment_item>-rowno = sy-tabix.
            lv_total_amount += <ls_payment_item>-paymentamount.
          ENDLOOP.

          GET TIME STAMP FIELD DATA(lv_ts).
          TRY.
              DATA(lv_tz) = cl_abap_context_info=>get_user_time_zone(  ) .
              CONVERT TIME STAMP lv_ts TIME ZONE lv_tz INTO DATE ls_local_time_info-date TIME ls_local_time_info-time.
              CONVERT DATE ls_local_time_info-date TIME ls_local_time_info-time INTO TIME STAMP ls_local_time_info-timestamp TIME ZONE 'UTC'.
            CATCH cx_abap_context_info_error.
          ENDTRY.

          DATA(lv_print_date) = |{ ls_local_time_info-date+6(2) }.{ ls_local_time_info-date+4(2) }.{ ls_local_time_info-date(4) }|.

          SELECT SINGLE * FROM i_bank_2 WHERE bankinternalid = @lv_bankinternalid INTO @DATA(ls_bank).

          CALL TRANSFORMATION ytr_pym_printout
            SOURCE
              company_info  = ls_company_info
              payment_items = lt_payment_items
              print_date    = lv_print_date
              total_amount  = lv_total_amount
              company_iban  = lv_companyiban
              bank_branch   = ls_bank-bankbranch
              bank_name     = ls_bank-bankname
              city_name     = ls_bank-shortcityname
            RESULT XML DATA(lv_xml).

          DATA(lo_reader) = cl_fp_form_reader=>create_form_reader( 'YPYM_PRINTOUT' ).
          cl_fp_ads_util=>render_pdf(
            EXPORTING
              iv_xml_data   = lv_xml
              iv_xdp_layout = lo_reader->get_layout( )
              iv_locale     = CONV #( 'tr_TR' )
            IMPORTING
              ev_pdf        = DATA(ev_pdf)
          ).

          IF ev_pdf IS INITIAL.
            APPEND VALUE #( messagetype = 'E' message = 'PDF oluşturulamadı.' ) TO ms_response-messages.
          ELSE.
            ms_response-pdf = cl_web_http_utility=>encode_x_base64( unencoded = ev_pdf ).
          ENDIF.
        CATCH cx_root INTO DATA(lx_error).
          APPEND VALUE #( messagetype = 'E' message = lx_error->get_text( ) ) TO ms_response-messages.
      ENDTRY.
    ENDIF.
    DATA(lv_response_body) = /ui2/cl_json=>serialize( EXPORTING data = ms_response ).
    response->set_text( lv_response_body ).
    response->set_header_field( i_name = mc_header_content i_value = mc_content_type ).

  ENDMETHOD.