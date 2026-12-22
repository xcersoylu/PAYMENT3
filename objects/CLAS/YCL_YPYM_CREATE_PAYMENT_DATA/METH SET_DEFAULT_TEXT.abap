  METHOD set_default_text.

    FIELD-SYMBOLS:
      <lv_value> TYPE any.

    DATA:
      lv_component      TYPE string,
      lv_placeholder    TYPE string,
      lv_value          TYPE string,
      lv_offset         TYPE i,
      lv_length         TYPE i,
      lv_search_from    TYPE i,
      lv_remaining_from TYPE i.

    rv_text = iv_template.

    WHILE lv_search_from < strlen( rv_text ).

      FIND FIRST OCCURRENCE OF REGEX '\{[^}]+\}'
        IN rv_text+lv_search_from
        MATCH OFFSET lv_offset
        MATCH LENGTH lv_length.

      IF sy-subrc <> 0.
        EXIT.
      ENDIF.

      lv_offset = lv_offset + lv_search_from.

      lv_placeholder = rv_text+lv_offset(lv_length).

      DATA(lv_component_length) = lv_length - 2.

      IF lv_component_length > 0.
        lv_component = lv_placeholder+1(lv_component_length).
      ELSE.
        CLEAR lv_component.
      ENDIF.

      CONDENSE lv_component.
      TRANSLATE lv_component TO UPPER CASE.

      UNASSIGN <lv_value>.

      ASSIGN COMPONENT lv_component
        OF STRUCTURE is_data
        TO <lv_value>.

      IF sy-subrc = 0.

        lv_value = |{ <lv_value> }|.

        lv_remaining_from = lv_offset + lv_length.

        rv_text =
          rv_text(lv_offset) &&
          lv_value &&
          rv_text+lv_remaining_from.

        lv_search_from = lv_offset + strlen( lv_value ).

      ELSE.

        lv_search_from = lv_offset + lv_length.

      ENDIF.

    ENDWHILE.

  ENDMETHOD.