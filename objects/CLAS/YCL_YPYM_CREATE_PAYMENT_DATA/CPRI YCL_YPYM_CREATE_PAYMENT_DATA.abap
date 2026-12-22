  PRIVATE SECTION.
    DATA: ms_request  TYPE ypym_s_create_payment_data_req,
          ms_response TYPE ypym_s_create_payment_data_res.
    CONSTANTS: mc_header_content TYPE string VALUE 'content-type',
               mc_content_type   TYPE string VALUE 'text/json'.
    METHODS set_default_text
      IMPORTING
        iv_template    TYPE string
        is_data        TYPE ypym_s_create_payment_data
      RETURNING
        VALUE(rv_text) TYPE string.