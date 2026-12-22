managed implementation in class zbp_i_pym_ddl_printout unique;
strict ( 2 );

define behavior for YI_PYM_DDL_PRINTOUT //alias <alias_name>
persistent table ypym_t_printout
lock master
authorization master ( instance )
//etag master <field_name>
{
  create ( authorization : global );
  update;
  delete;
  field ( readonly : update ) Companycode;
  mapping for ypym_t_printout
    {
      Companycode             = companycode;
      Companyname             = companyname;
      Address1                = address1;
      Address2                = address2;
      Phone                   = phone;
      Fax                     = fax;
      Url                     = url;
      Email                   = email;
      Taxoffice               = taxoffice;
      Taxnumber               = taxnumber;
      Traderegistrationnumber = traderegistrationnumber;
    }
}