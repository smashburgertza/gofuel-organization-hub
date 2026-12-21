export type Json =
  | string
  | number
  | boolean
  | null
  | { [key: string]: Json | undefined }
  | Json[]

export type Database = {
  // Allows to automatically instantiate createClient with right options
  // instead of createClient<Database, { PostgrestVersion: 'XX' }>(URL, KEY)
  __InternalSupabase: {
    PostgrestVersion: "17.2"
  }
  public: {
    Tables: {
      account_mappings: {
        Row: {
          account_id: string
          id: string
          legal_entity_id: string
          organization_id: string
          product_id: string | null
          role: string
          updated_at: string
          updated_by: string | null
        }
        ComputedFields: never
        Insert: {
          account_id: string
          id?: string
          legal_entity_id: string
          organization_id: string
          product_id?: string | null
          role: string
          updated_at?: string
          updated_by?: string | null
        }
        Update: {
          account_id?: string
          id?: string
          legal_entity_id?: string
          organization_id?: string
          product_id?: string | null
          role?: string
          updated_at?: string
          updated_by?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "account_mappings_legal_entity_id_account_id_fkey"
            columns: ["legal_entity_id", "account_id"]
            isOneToOne: false
            referencedRelation: "chart_of_accounts"
            referencedColumns: ["legal_entity_id", "id"]
          },
          {
            foreignKeyName: "account_mappings_organization_id_legal_entity_id_fkey"
            columns: ["organization_id", "legal_entity_id"]
            isOneToOne: false
            referencedRelation: "legal_entities"
            referencedColumns: ["organization_id", "id"]
          },
          {
            foreignKeyName: "account_mappings_organization_id_product_id_fkey"
            columns: ["organization_id", "product_id"]
            isOneToOne: false
            referencedRelation: "fuel_products"
            referencedColumns: ["organization_id", "id"]
          },
        ]
      }
      accounting_periods: {
        Row: {
          closed_at: string | null
          closed_by: string | null
          created_at: string
          end_date: string
          id: string
          legal_entity_id: string
          name: string
          organization_id: string
          start_date: string
          status: string
        }
        ComputedFields: never
        Insert: {
          closed_at?: string | null
          closed_by?: string | null
          created_at?: string
          end_date: string
          id?: string
          legal_entity_id: string
          name: string
          organization_id: string
          start_date: string
          status?: string
        }
        Update: {
          closed_at?: string | null
          closed_by?: string | null
          created_at?: string
          end_date?: string
          id?: string
          legal_entity_id?: string
          name?: string
          organization_id?: string
          start_date?: string
          status?: string
        }
        Relationships: [
          {
            foreignKeyName: "accounting_periods_organization_id_fkey"
            columns: ["organization_id"]
            isOneToOne: false
            referencedRelation: "organizations"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "accounting_periods_organization_id_legal_entity_id_fkey"
            columns: ["organization_id", "legal_entity_id"]
            isOneToOne: false
            referencedRelation: "legal_entities"
            referencedColumns: ["organization_id", "id"]
          },
        ]
      }
      accounting_settings: {
        Row: {
          costing_method: string
          legal_entity_id: string
          mappings_confirmed_at: string | null
          mappings_confirmed_by: string | null
          operational_posting_from: string | null
          organization_id: string
          sales_tax_policy: string
          sales_tax_rate_pct: number | null
          updated_at: string
          updated_by: string | null
        }
        ComputedFields: never
        Insert: {
          costing_method?: string
          legal_entity_id: string
          mappings_confirmed_at?: string | null
          mappings_confirmed_by?: string | null
          operational_posting_from?: string | null
          organization_id: string
          sales_tax_policy?: string
          sales_tax_rate_pct?: number | null
          updated_at?: string
          updated_by?: string | null
        }
        Update: {
          costing_method?: string
          legal_entity_id?: string
          mappings_confirmed_at?: string | null
          mappings_confirmed_by?: string | null
          operational_posting_from?: string | null
          organization_id?: string
          sales_tax_policy?: string
          sales_tax_rate_pct?: number | null
          updated_at?: string
          updated_by?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "accounting_settings_organization_id_legal_entity_id_fkey"
            columns: ["organization_id", "legal_entity_id"]
            isOneToOne: false
            referencedRelation: "legal_entities"
            referencedColumns: ["organization_id", "id"]
          },
        ]
      }
      approval_rules: {
        Row: {
          legal_entity_id: string
          organization_id: string
          second_approval_from: number | null
          subject: string
          updated_at: string
          updated_by: string | null
        }
        ComputedFields: never
        Insert: {
          legal_entity_id: string
          organization_id: string
          second_approval_from?: number | null
          subject: string
          updated_at?: string
          updated_by?: string | null
        }
        Update: {
          legal_entity_id?: string
          organization_id?: string
          second_approval_from?: number | null
          subject?: string
          updated_at?: string
          updated_by?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "approval_rules_organization_id_legal_entity_id_fkey"
            columns: ["organization_id", "legal_entity_id"]
            isOneToOne: false
            referencedRelation: "legal_entities"
            referencedColumns: ["organization_id", "id"]
          },
        ]
      }
      approvals: {
        Row: {
          action: string
          actor_id: string
          created_at: string
          id: string
          legal_entity_id: string
          organization_id: string
          reason: string | null
          station_id: string
          subject_id: string
          subject_type: string
        }
        ComputedFields: never
        Insert: {
          action: string
          actor_id: string
          created_at?: string
          id?: string
          legal_entity_id: string
          organization_id: string
          reason?: string | null
          station_id: string
          subject_id: string
          subject_type: string
        }
        Update: {
          action?: string
          actor_id?: string
          created_at?: string
          id?: string
          legal_entity_id?: string
          organization_id?: string
          reason?: string | null
          station_id?: string
          subject_id?: string
          subject_type?: string
        }
        Relationships: [
          {
            foreignKeyName: "approvals_organization_id_legal_entity_id_station_id_fkey"
            columns: ["organization_id", "legal_entity_id", "station_id"]
            isOneToOne: false
            referencedRelation: "stations"
            referencedColumns: ["organization_id", "legal_entity_id", "id"]
          },
        ]
      }
      audit_logs: {
        Row: {
          action: string
          actor_id: string | null
          created_at: string
          id: string
          new_value: Json | null
          old_value: Json | null
          organization_id: string | null
          reason: string | null
          record_id: string | null
          source: string
          table_name: string
        }
        ComputedFields: never
        Insert: {
          action: string
          actor_id?: string | null
          created_at?: string
          id?: string
          new_value?: Json | null
          old_value?: Json | null
          organization_id?: string | null
          reason?: string | null
          record_id?: string | null
          source?: string
          table_name: string
        }
        Update: {
          action?: string
          actor_id?: string | null
          created_at?: string
          id?: string
          new_value?: Json | null
          old_value?: Json | null
          organization_id?: string | null
          reason?: string | null
          record_id?: string | null
          source?: string
          table_name?: string
        }
        Relationships: [
          {
            foreignKeyName: "audit_logs_organization_id_fkey"
            columns: ["organization_id"]
            isOneToOne: false
            referencedRelation: "organizations"
            referencedColumns: ["id"]
          },
        ]
      }
      bank_line_matches: {
        Row: {
          journal_line_id: string
          legal_entity_id: string
          organization_id: string
          statement_line_id: string
        }
        ComputedFields: never
        Insert: {
          journal_line_id: string
          legal_entity_id: string
          organization_id: string
          statement_line_id: string
        }
        Update: {
          journal_line_id?: string
          legal_entity_id?: string
          organization_id?: string
          statement_line_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "bank_line_matches_journal_line_id_fkey"
            columns: ["journal_line_id"]
            isOneToOne: true
            referencedRelation: "journal_lines"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "bank_line_matches_journal_line_id_fkey"
            columns: ["journal_line_id"]
            isOneToOne: true
            referencedRelation: "ledger_lines_view"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "bank_line_matches_organization_id_legal_entity_id_fkey"
            columns: ["organization_id", "legal_entity_id"]
            isOneToOne: false
            referencedRelation: "legal_entities"
            referencedColumns: ["organization_id", "id"]
          },
          {
            foreignKeyName: "bank_line_matches_statement_line_id_fkey"
            columns: ["statement_line_id"]
            isOneToOne: false
            referencedRelation: "bank_statement_lines"
            referencedColumns: ["id"]
          },
        ]
      }
      bank_statement_imports: {
        Row: {
          file_name: string
          financial_account_id: string
          id: string
          imported_at: string
          imported_by: string
          legal_entity_id: string
          line_count: number
          organization_id: string
          skipped_count: number
        }
        ComputedFields: never
        Insert: {
          file_name: string
          financial_account_id: string
          id?: string
          imported_at?: string
          imported_by: string
          legal_entity_id: string
          line_count: number
          organization_id: string
          skipped_count?: number
        }
        Update: {
          file_name?: string
          financial_account_id?: string
          id?: string
          imported_at?: string
          imported_by?: string
          legal_entity_id?: string
          line_count?: number
          organization_id?: string
          skipped_count?: number
        }
        Relationships: [
          {
            foreignKeyName: "bank_statement_imports_legal_entity_id_financial_account_i_fkey"
            columns: ["legal_entity_id", "financial_account_id"]
            isOneToOne: false
            referencedRelation: "financial_accounts"
            referencedColumns: ["legal_entity_id", "id"]
          },
          {
            foreignKeyName: "bank_statement_imports_organization_id_legal_entity_id_fkey"
            columns: ["organization_id", "legal_entity_id"]
            isOneToOne: false
            referencedRelation: "legal_entities"
            referencedColumns: ["organization_id", "id"]
          },
        ]
      }
      bank_statement_lines: {
        Row: {
          amount: number
          dedupe_key: string
          description: string
          financial_account_id: string
          id: string
          import_id: string
          legal_entity_id: string
          line_date: string
          matched_at: string | null
          matched_by: string | null
          organization_id: string
          reference: string | null
          status: string
        }
        ComputedFields: never
        Insert: {
          amount: number
          dedupe_key: string
          description: string
          financial_account_id: string
          id?: string
          import_id: string
          legal_entity_id: string
          line_date: string
          matched_at?: string | null
          matched_by?: string | null
          organization_id: string
          reference?: string | null
          status?: string
        }
        Update: {
          amount?: number
          dedupe_key?: string
          description?: string
          financial_account_id?: string
          id?: string
          import_id?: string
          legal_entity_id?: string
          line_date?: string
          matched_at?: string | null
          matched_by?: string | null
          organization_id?: string
          reference?: string | null
          status?: string
        }
        Relationships: [
          {
            foreignKeyName: "bank_statement_lines_legal_entity_id_financial_account_id_fkey"
            columns: ["legal_entity_id", "financial_account_id"]
            isOneToOne: false
            referencedRelation: "financial_accounts"
            referencedColumns: ["legal_entity_id", "id"]
          },
          {
            foreignKeyName: "bank_statement_lines_legal_entity_id_import_id_fkey"
            columns: ["legal_entity_id", "import_id"]
            isOneToOne: false
            referencedRelation: "bank_statement_imports"
            referencedColumns: ["legal_entity_id", "id"]
          },
          {
            foreignKeyName: "bank_statement_lines_organization_id_legal_entity_id_fkey"
            columns: ["organization_id", "legal_entity_id"]
            isOneToOne: false
            referencedRelation: "legal_entities"
            referencedColumns: ["organization_id", "id"]
          },
        ]
      }
      cash_transfers: {
        Row: {
          amount: number
          charges: number
          created_at: string
          created_by: string
          decided_reason: string | null
          from_account_id: string | null
          from_role: string | null
          id: string
          idempotency_key: string
          journal_entry_id: string | null
          legal_entity_id: string
          note: string | null
          organization_id: string
          posted_at: string | null
          posted_by: string | null
          reference: string | null
          reversal_journal_entry_id: string | null
          reversal_reason: string | null
          reversed_at: string | null
          reversed_by: string | null
          station_id: string | null
          status: string
          to_account_id: string | null
          to_role: string | null
          transfer_date: string
        }
        ComputedFields: never
        Insert: {
          amount: number
          charges?: number
          created_at?: string
          created_by: string
          decided_reason?: string | null
          from_account_id?: string | null
          from_role?: string | null
          id?: string
          idempotency_key: string
          journal_entry_id?: string | null
          legal_entity_id: string
          note?: string | null
          organization_id: string
          posted_at?: string | null
          posted_by?: string | null
          reference?: string | null
          reversal_journal_entry_id?: string | null
          reversal_reason?: string | null
          reversed_at?: string | null
          reversed_by?: string | null
          station_id?: string | null
          status?: string
          to_account_id?: string | null
          to_role?: string | null
          transfer_date: string
        }
        Update: {
          amount?: number
          charges?: number
          created_at?: string
          created_by?: string
          decided_reason?: string | null
          from_account_id?: string | null
          from_role?: string | null
          id?: string
          idempotency_key?: string
          journal_entry_id?: string | null
          legal_entity_id?: string
          note?: string | null
          organization_id?: string
          posted_at?: string | null
          posted_by?: string | null
          reference?: string | null
          reversal_journal_entry_id?: string | null
          reversal_reason?: string | null
          reversed_at?: string | null
          reversed_by?: string | null
          station_id?: string | null
          status?: string
          to_account_id?: string | null
          to_role?: string | null
          transfer_date?: string
        }
        Relationships: [
          {
            foreignKeyName: "cash_transfers_journal_entry_id_fkey"
            columns: ["journal_entry_id"]
            isOneToOne: false
            referencedRelation: "journal_entries"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "cash_transfers_legal_entity_id_from_account_id_fkey"
            columns: ["legal_entity_id", "from_account_id"]
            isOneToOne: false
            referencedRelation: "financial_accounts"
            referencedColumns: ["legal_entity_id", "id"]
          },
          {
            foreignKeyName: "cash_transfers_legal_entity_id_to_account_id_fkey"
            columns: ["legal_entity_id", "to_account_id"]
            isOneToOne: false
            referencedRelation: "financial_accounts"
            referencedColumns: ["legal_entity_id", "id"]
          },
          {
            foreignKeyName: "cash_transfers_organization_id_legal_entity_id_fkey"
            columns: ["organization_id", "legal_entity_id"]
            isOneToOne: false
            referencedRelation: "legal_entities"
            referencedColumns: ["organization_id", "id"]
          },
          {
            foreignKeyName: "cash_transfers_organization_id_legal_entity_id_station_id_fkey"
            columns: ["organization_id", "legal_entity_id", "station_id"]
            isOneToOne: false
            referencedRelation: "stations"
            referencedColumns: ["organization_id", "legal_entity_id", "id"]
          },
          {
            foreignKeyName: "cash_transfers_reversal_journal_entry_id_fkey"
            columns: ["reversal_journal_entry_id"]
            isOneToOne: false
            referencedRelation: "journal_entries"
            referencedColumns: ["id"]
          },
        ]
      }
      chart_of_accounts: {
        Row: {
          account_type: string
          code: string
          created_at: string
          id: string
          is_active: boolean
          is_postable: boolean
          legal_entity_id: string
          name: string
          normal_balance: string
          organization_id: string
          pl_section: string | null
          subtype: string
        }
        ComputedFields: never
        Insert: {
          account_type: string
          code: string
          created_at?: string
          id?: string
          is_active?: boolean
          is_postable?: boolean
          legal_entity_id: string
          name: string
          normal_balance: string
          organization_id: string
          pl_section?: string | null
          subtype?: string
        }
        Update: {
          account_type?: string
          code?: string
          created_at?: string
          id?: string
          is_active?: boolean
          is_postable?: boolean
          legal_entity_id?: string
          name?: string
          normal_balance?: string
          organization_id?: string
          pl_section?: string | null
          subtype?: string
        }
        Relationships: [
          {
            foreignKeyName: "chart_of_accounts_organization_id_fkey"
            columns: ["organization_id"]
            isOneToOne: false
            referencedRelation: "organizations"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "chart_of_accounts_organization_id_legal_entity_id_fkey"
            columns: ["organization_id", "legal_entity_id"]
            isOneToOne: false
            referencedRelation: "legal_entities"
            referencedColumns: ["organization_id", "id"]
          },
        ]
      }
      daily_station_reports: {
        Row: {
          approved_at: string | null
          approved_by: string | null
          approved_shift_count: number
          business_date: string
          generated_at: string
          generated_by: string | null
          id: string
          late_shift_count: number
          legal_entity_id: string
          missing: NonNullable<Json>
          organization_id: string
          shift_count: number
          source_runs: NonNullable<Json>
          station_id: string
          status: string
          totals: NonNullable<Json>
          version: number
        }
        ComputedFields: never
        Insert: {
          approved_at?: string | null
          approved_by?: string | null
          approved_shift_count: number
          business_date: string
          generated_at?: string
          generated_by?: string | null
          id?: string
          late_shift_count: number
          legal_entity_id: string
          missing?: NonNullable<Json>
          organization_id: string
          shift_count: number
          source_runs?: NonNullable<Json>
          station_id: string
          status?: string
          totals: NonNullable<Json>
          version?: number
        }
        Update: {
          approved_at?: string | null
          approved_by?: string | null
          approved_shift_count?: number
          business_date?: string
          generated_at?: string
          generated_by?: string | null
          id?: string
          late_shift_count?: number
          legal_entity_id?: string
          missing?: NonNullable<Json>
          organization_id?: string
          shift_count?: number
          source_runs?: NonNullable<Json>
          station_id?: string
          status?: string
          totals?: NonNullable<Json>
          version?: number
        }
        Relationships: [
          {
            foreignKeyName: "daily_station_reports_organization_id_legal_entity_id_stat_fkey"
            columns: ["organization_id", "legal_entity_id", "station_id"]
            isOneToOne: false
            referencedRelation: "stations"
            referencedColumns: ["organization_id", "legal_entity_id", "id"]
          },
        ]
      }
      difference_writeoffs: {
        Row: {
          amount: number
          case_id: string | null
          created_at: string
          created_by: string
          decided_reason: string | null
          id: string
          journal_entry_id: string | null
          kind: string
          legal_entity_id: string
          organization_id: string
          posted_at: string | null
          posted_by: string | null
          reason: string
          reversal_journal_entry_id: string | null
          reversal_reason: string | null
          reversed_at: string | null
          reversed_by: string | null
          station_id: string
          status: string
          writeoff_date: string
        }
        ComputedFields: never
        Insert: {
          amount: number
          case_id?: string | null
          created_at?: string
          created_by: string
          decided_reason?: string | null
          id?: string
          journal_entry_id?: string | null
          kind: string
          legal_entity_id: string
          organization_id: string
          posted_at?: string | null
          posted_by?: string | null
          reason: string
          reversal_journal_entry_id?: string | null
          reversal_reason?: string | null
          reversed_at?: string | null
          reversed_by?: string | null
          station_id: string
          status?: string
          writeoff_date: string
        }
        Update: {
          amount?: number
          case_id?: string | null
          created_at?: string
          created_by?: string
          decided_reason?: string | null
          id?: string
          journal_entry_id?: string | null
          kind?: string
          legal_entity_id?: string
          organization_id?: string
          posted_at?: string | null
          posted_by?: string | null
          reason?: string
          reversal_journal_entry_id?: string | null
          reversal_reason?: string | null
          reversed_at?: string | null
          reversed_by?: string | null
          station_id?: string
          status?: string
          writeoff_date?: string
        }
        Relationships: [
          {
            foreignKeyName: "difference_writeoffs_case_id_fkey"
            columns: ["case_id"]
            isOneToOne: false
            referencedRelation: "discrepancy_cases"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "difference_writeoffs_journal_entry_id_fkey"
            columns: ["journal_entry_id"]
            isOneToOne: false
            referencedRelation: "journal_entries"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "difference_writeoffs_organization_id_legal_entity_id_stati_fkey"
            columns: ["organization_id", "legal_entity_id", "station_id"]
            isOneToOne: false
            referencedRelation: "stations"
            referencedColumns: ["organization_id", "legal_entity_id", "id"]
          },
          {
            foreignKeyName: "difference_writeoffs_reversal_journal_entry_id_fkey"
            columns: ["reversal_journal_entry_id"]
            isOneToOne: false
            referencedRelation: "journal_entries"
            referencedColumns: ["id"]
          },
        ]
      }
      discrepancy_case_events: {
        Row: {
          actor_id: string | null
          case_id: string
          created_at: string
          data: Json | null
          event_type: string
          id: string
          note: string | null
          organization_id: string
          station_id: string
        }
        ComputedFields: never
        Insert: {
          actor_id?: string | null
          case_id: string
          created_at?: string
          data?: Json | null
          event_type: string
          id?: string
          note?: string | null
          organization_id: string
          station_id: string
        }
        Update: {
          actor_id?: string | null
          case_id?: string
          created_at?: string
          data?: Json | null
          event_type?: string
          id?: string
          note?: string | null
          organization_id?: string
          station_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "discrepancy_case_events_station_id_case_id_fkey"
            columns: ["station_id", "case_id"]
            isOneToOne: false
            referencedRelation: "discrepancy_cases"
            referencedColumns: ["station_id", "id"]
          },
        ]
      }
      discrepancy_cases: {
        Row: {
          amount: number | null
          assigned_to: string | null
          case_type: string
          closed_at: string | null
          closed_by: string | null
          closure_reason: string | null
          current_checked_at: string | null
          current_run_id: string | null
          current_state: string
          current_verification: string | null
          id: string
          last_reopened_at: string | null
          legal_entity_id: string
          litres: number | null
          opened_at: string
          opened_by: string | null
          organization_id: string
          original_amount: number | null
          original_litres: number | null
          original_severity: string | null
          reopened_count: number
          resolution: string | null
          response_due_at: string | null
          row_version: number
          severity: string
          source_id: string
          source_key: string
          source_type: string
          station_id: string
          status: string
          summary: string
          title: string
        }
        ComputedFields: never
        Insert: {
          amount?: number | null
          assigned_to?: string | null
          case_type: string
          closed_at?: string | null
          closed_by?: string | null
          closure_reason?: string | null
          current_checked_at?: string | null
          current_run_id?: string | null
          current_state?: string
          current_verification?: string | null
          id?: string
          last_reopened_at?: string | null
          legal_entity_id: string
          litres?: number | null
          opened_at?: string
          opened_by?: string | null
          organization_id: string
          original_amount?: number | null
          original_litres?: number | null
          original_severity?: string | null
          reopened_count?: number
          resolution?: string | null
          response_due_at?: string | null
          row_version?: number
          severity: string
          source_id: string
          source_key: string
          source_type: string
          station_id: string
          status?: string
          summary: string
          title: string
        }
        Update: {
          amount?: number | null
          assigned_to?: string | null
          case_type?: string
          closed_at?: string | null
          closed_by?: string | null
          closure_reason?: string | null
          current_checked_at?: string | null
          current_run_id?: string | null
          current_state?: string
          current_verification?: string | null
          id?: string
          last_reopened_at?: string | null
          legal_entity_id?: string
          litres?: number | null
          opened_at?: string
          opened_by?: string | null
          organization_id?: string
          original_amount?: number | null
          original_litres?: number | null
          original_severity?: string | null
          reopened_count?: number
          resolution?: string | null
          response_due_at?: string | null
          row_version?: number
          severity?: string
          source_id?: string
          source_key?: string
          source_type?: string
          station_id?: string
          status?: string
          summary?: string
          title?: string
        }
        Relationships: [
          {
            foreignKeyName: "discrepancy_cases_current_run_id_fkey"
            columns: ["current_run_id"]
            isOneToOne: false
            referencedRelation: "reconciliation_runs"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "discrepancy_cases_organization_id_legal_entity_id_station__fkey"
            columns: ["organization_id", "legal_entity_id", "station_id"]
            isOneToOne: false
            referencedRelation: "stations"
            referencedColumns: ["organization_id", "legal_entity_id", "id"]
          },
        ]
      }
      evidence_files: {
        Row: {
          file_name: string
          id: string
          legal_entity_id: string
          mime_type: string
          note: string | null
          organization_id: string
          size_bytes: number
          station_id: string
          storage_etag: string | null
          storage_path: string
          subject_id: string
          subject_type: string
          uploaded_at: string
          uploaded_by: string
        }
        ComputedFields: never
        Insert: {
          file_name: string
          id?: string
          legal_entity_id: string
          mime_type: string
          note?: string | null
          organization_id: string
          size_bytes: number
          station_id: string
          storage_etag?: string | null
          storage_path: string
          subject_id: string
          subject_type: string
          uploaded_at?: string
          uploaded_by: string
        }
        Update: {
          file_name?: string
          id?: string
          legal_entity_id?: string
          mime_type?: string
          note?: string | null
          organization_id?: string
          size_bytes?: number
          station_id?: string
          storage_etag?: string | null
          storage_path?: string
          subject_id?: string
          subject_type?: string
          uploaded_at?: string
          uploaded_by?: string
        }
        Relationships: [
          {
            foreignKeyName: "evidence_files_organization_id_legal_entity_id_station_id_fkey"
            columns: ["organization_id", "legal_entity_id", "station_id"]
            isOneToOne: false
            referencedRelation: "stations"
            referencedColumns: ["organization_id", "legal_entity_id", "id"]
          },
        ]
      }
      expense_categories: {
        Row: {
          account_id: string
          created_at: string
          id: string
          is_active: boolean
          legal_entity_id: string
          name: string
          organization_id: string
          updated_at: string
          updated_by: string | null
        }
        ComputedFields: never
        Insert: {
          account_id: string
          created_at?: string
          id?: string
          is_active?: boolean
          legal_entity_id: string
          name: string
          organization_id: string
          updated_at?: string
          updated_by?: string | null
        }
        Update: {
          account_id?: string
          created_at?: string
          id?: string
          is_active?: boolean
          legal_entity_id?: string
          name?: string
          organization_id?: string
          updated_at?: string
          updated_by?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "expense_categories_legal_entity_id_account_id_fkey"
            columns: ["legal_entity_id", "account_id"]
            isOneToOne: false
            referencedRelation: "chart_of_accounts"
            referencedColumns: ["legal_entity_id", "id"]
          },
          {
            foreignKeyName: "expense_categories_organization_id_legal_entity_id_fkey"
            columns: ["organization_id", "legal_entity_id"]
            isOneToOne: false
            referencedRelation: "legal_entities"
            referencedColumns: ["organization_id", "id"]
          },
        ]
      }
      expense_templates: {
        Row: {
          amount: number
          category_id: string
          created_at: string
          day_of_month: number
          id: string
          is_active: boolean
          legal_entity_id: string
          name: string
          organization_id: string
          payee: string
          station_id: string | null
          updated_at: string
          updated_by: string | null
        }
        ComputedFields: never
        Insert: {
          amount: number
          category_id: string
          created_at?: string
          day_of_month: number
          id?: string
          is_active?: boolean
          legal_entity_id: string
          name: string
          organization_id: string
          payee: string
          station_id?: string | null
          updated_at?: string
          updated_by?: string | null
        }
        Update: {
          amount?: number
          category_id?: string
          created_at?: string
          day_of_month?: number
          id?: string
          is_active?: boolean
          legal_entity_id?: string
          name?: string
          organization_id?: string
          payee?: string
          station_id?: string | null
          updated_at?: string
          updated_by?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "expense_templates_legal_entity_id_category_id_fkey"
            columns: ["legal_entity_id", "category_id"]
            isOneToOne: false
            referencedRelation: "expense_categories"
            referencedColumns: ["legal_entity_id", "id"]
          },
          {
            foreignKeyName: "expense_templates_organization_id_legal_entity_id_fkey"
            columns: ["organization_id", "legal_entity_id"]
            isOneToOne: false
            referencedRelation: "legal_entities"
            referencedColumns: ["organization_id", "id"]
          },
          {
            foreignKeyName: "expense_templates_organization_id_legal_entity_id_station__fkey"
            columns: ["organization_id", "legal_entity_id", "station_id"]
            isOneToOne: false
            referencedRelation: "stations"
            referencedColumns: ["organization_id", "legal_entity_id", "id"]
          },
        ]
      }
      expenses: {
        Row: {
          amount: number
          category_id: string
          created_at: string
          created_by: string
          decided_reason: string | null
          description: string
          duplicate_note: string | null
          expense_date: string
          expense_number: number
          financial_account_id: string | null
          id: string
          journal_entry_id: string | null
          legal_entity_id: string
          organization_id: string
          paid_from: string
          party_document_id: string | null
          party_id: string | null
          payee: string
          posted_at: string | null
          posted_by: string | null
          reference: string | null
          reversal_journal_entry_id: string | null
          reversal_reason: string | null
          reversed_at: string | null
          reversed_by: string | null
          station_id: string | null
          status: string
          submitted_at: string | null
          tax_amount: number
          tax_code_id: string | null
          template_id: string | null
          template_month: string | null
        }
        ComputedFields: never
        Insert: {
          amount: number
          category_id: string
          created_at?: string
          created_by: string
          decided_reason?: string | null
          description: string
          duplicate_note?: string | null
          expense_date: string
          expense_number?: never
          financial_account_id?: string | null
          id?: string
          journal_entry_id?: string | null
          legal_entity_id: string
          organization_id: string
          paid_from: string
          party_document_id?: string | null
          party_id?: string | null
          payee: string
          posted_at?: string | null
          posted_by?: string | null
          reference?: string | null
          reversal_journal_entry_id?: string | null
          reversal_reason?: string | null
          reversed_at?: string | null
          reversed_by?: string | null
          station_id?: string | null
          status?: string
          submitted_at?: string | null
          tax_amount?: number
          tax_code_id?: string | null
          template_id?: string | null
          template_month?: string | null
        }
        Update: {
          amount?: number
          category_id?: string
          created_at?: string
          created_by?: string
          decided_reason?: string | null
          description?: string
          duplicate_note?: string | null
          expense_date?: string
          expense_number?: never
          financial_account_id?: string | null
          id?: string
          journal_entry_id?: string | null
          legal_entity_id?: string
          organization_id?: string
          paid_from?: string
          party_document_id?: string | null
          party_id?: string | null
          payee?: string
          posted_at?: string | null
          posted_by?: string | null
          reference?: string | null
          reversal_journal_entry_id?: string | null
          reversal_reason?: string | null
          reversed_at?: string | null
          reversed_by?: string | null
          station_id?: string | null
          status?: string
          submitted_at?: string | null
          tax_amount?: number
          tax_code_id?: string | null
          template_id?: string | null
          template_month?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "expenses_journal_entry_id_fkey"
            columns: ["journal_entry_id"]
            isOneToOne: false
            referencedRelation: "journal_entries"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "expenses_legal_entity_id_category_id_fkey"
            columns: ["legal_entity_id", "category_id"]
            isOneToOne: false
            referencedRelation: "expense_categories"
            referencedColumns: ["legal_entity_id", "id"]
          },
          {
            foreignKeyName: "expenses_legal_entity_id_financial_account_id_fkey"
            columns: ["legal_entity_id", "financial_account_id"]
            isOneToOne: false
            referencedRelation: "financial_accounts"
            referencedColumns: ["legal_entity_id", "id"]
          },
          {
            foreignKeyName: "expenses_legal_entity_id_party_document_id_fkey"
            columns: ["legal_entity_id", "party_document_id"]
            isOneToOne: false
            referencedRelation: "party_documents"
            referencedColumns: ["legal_entity_id", "id"]
          },
          {
            foreignKeyName: "expenses_legal_entity_id_party_id_fkey"
            columns: ["legal_entity_id", "party_id"]
            isOneToOne: false
            referencedRelation: "parties"
            referencedColumns: ["legal_entity_id", "id"]
          },
          {
            foreignKeyName: "expenses_legal_entity_id_tax_code_id_fkey"
            columns: ["legal_entity_id", "tax_code_id"]
            isOneToOne: false
            referencedRelation: "tax_codes"
            referencedColumns: ["legal_entity_id", "id"]
          },
          {
            foreignKeyName: "expenses_legal_entity_id_template_id_fkey"
            columns: ["legal_entity_id", "template_id"]
            isOneToOne: false
            referencedRelation: "expense_templates"
            referencedColumns: ["legal_entity_id", "id"]
          },
          {
            foreignKeyName: "expenses_organization_id_legal_entity_id_fkey"
            columns: ["organization_id", "legal_entity_id"]
            isOneToOne: false
            referencedRelation: "legal_entities"
            referencedColumns: ["organization_id", "id"]
          },
          {
            foreignKeyName: "expenses_organization_id_legal_entity_id_station_id_fkey"
            columns: ["organization_id", "legal_entity_id", "station_id"]
            isOneToOne: false
            referencedRelation: "stations"
            referencedColumns: ["organization_id", "legal_entity_id", "id"]
          },
          {
            foreignKeyName: "expenses_reversal_journal_entry_id_fkey"
            columns: ["reversal_journal_entry_id"]
            isOneToOne: false
            referencedRelation: "journal_entries"
            referencedColumns: ["id"]
          },
        ]
      }
      feature_flags: {
        Row: {
          description: string
          enabled: boolean
          key: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          description?: string
          enabled?: boolean
          key: string
          updated_at?: string
        }
        Update: {
          description?: string
          enabled?: boolean
          key?: string
          updated_at?: string
        }
        Relationships: []
      }
      finance_approvals: {
        Row: {
          action: string
          actor_id: string
          created_at: string
          id: string
          legal_entity_id: string
          organization_id: string
          reason: string | null
          subject: string
          subject_id: string
        }
        ComputedFields: never
        Insert: {
          action: string
          actor_id: string
          created_at?: string
          id?: string
          legal_entity_id: string
          organization_id: string
          reason?: string | null
          subject: string
          subject_id: string
        }
        Update: {
          action?: string
          actor_id?: string
          created_at?: string
          id?: string
          legal_entity_id?: string
          organization_id?: string
          reason?: string | null
          subject?: string
          subject_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "finance_approvals_organization_id_legal_entity_id_fkey"
            columns: ["organization_id", "legal_entity_id"]
            isOneToOne: false
            referencedRelation: "legal_entities"
            referencedColumns: ["organization_id", "id"]
          },
        ]
      }
      financial_accounts: {
        Row: {
          account_id: string
          account_number: string | null
          bank_name: string | null
          created_at: string
          created_by: string | null
          id: string
          is_active: boolean
          kind: string
          legal_entity_id: string
          name: string
          organization_id: string
          station_id: string | null
          updated_at: string
          updated_by: string | null
        }
        ComputedFields: never
        Insert: {
          account_id: string
          account_number?: string | null
          bank_name?: string | null
          created_at?: string
          created_by?: string | null
          id?: string
          is_active?: boolean
          kind: string
          legal_entity_id: string
          name: string
          organization_id: string
          station_id?: string | null
          updated_at?: string
          updated_by?: string | null
        }
        Update: {
          account_id?: string
          account_number?: string | null
          bank_name?: string | null
          created_at?: string
          created_by?: string | null
          id?: string
          is_active?: boolean
          kind?: string
          legal_entity_id?: string
          name?: string
          organization_id?: string
          station_id?: string | null
          updated_at?: string
          updated_by?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "financial_accounts_legal_entity_id_account_id_fkey"
            columns: ["legal_entity_id", "account_id"]
            isOneToOne: false
            referencedRelation: "chart_of_accounts"
            referencedColumns: ["legal_entity_id", "id"]
          },
          {
            foreignKeyName: "financial_accounts_organization_id_legal_entity_id_fkey"
            columns: ["organization_id", "legal_entity_id"]
            isOneToOne: false
            referencedRelation: "legal_entities"
            referencedColumns: ["organization_id", "id"]
          },
          {
            foreignKeyName: "financial_accounts_organization_id_legal_entity_id_station_fkey"
            columns: ["organization_id", "legal_entity_id", "station_id"]
            isOneToOne: false
            referencedRelation: "stations"
            referencedColumns: ["organization_id", "legal_entity_id", "id"]
          },
        ]
      }
      fuel_deliveries: {
        Row: {
          adjustment_litres: number
          adjustment_reason: string | null
          after_reading_id: string | null
          after_volume: number
          before_reading_id: string | null
          before_volume: number
          decided_at: string | null
          decided_by: string | null
          decision_reason: string | null
          declared_litres: number
          delivery_note_number: string
          dispensed_during_litres: number
          driver_name: string | null
          finished_at: string | null
          id: string
          idempotency_key: string
          legal_entity_id: string
          measured_litres: number
          measurement_status: string
          ordered_litres: number | null
          organization_id: string
          other_inbound_litres: number
          outbound_during_litres: number
          product_id: string
          provenance: string
          recorded_at: string
          recorded_by: string
          returns_during_litres: number
          safety_exception: boolean
          started_at: string | null
          station_id: string
          status: string
          supplier_name: string
          supplier_reference: string | null
          tank_id: string
          tanker_registration: string | null
          unverified_reason: string | null
          variance_litres: number
        }
        ComputedFields: never
        Insert: {
          adjustment_litres?: number
          adjustment_reason?: string | null
          after_reading_id?: string | null
          after_volume: number
          before_reading_id?: string | null
          before_volume: number
          decided_at?: string | null
          decided_by?: string | null
          decision_reason?: string | null
          declared_litres: number
          delivery_note_number: string
          dispensed_during_litres?: number
          driver_name?: string | null
          finished_at?: string | null
          id?: string
          idempotency_key: string
          legal_entity_id: string
          measured_litres: number
          measurement_status: string
          ordered_litres?: number | null
          organization_id: string
          other_inbound_litres?: number
          outbound_during_litres?: number
          product_id: string
          provenance?: string
          recorded_at?: string
          recorded_by: string
          returns_during_litres?: number
          safety_exception?: boolean
          started_at?: string | null
          station_id: string
          status?: string
          supplier_name: string
          supplier_reference?: string | null
          tank_id: string
          tanker_registration?: string | null
          unverified_reason?: string | null
          variance_litres: number
        }
        Update: {
          adjustment_litres?: number
          adjustment_reason?: string | null
          after_reading_id?: string | null
          after_volume?: number
          before_reading_id?: string | null
          before_volume?: number
          decided_at?: string | null
          decided_by?: string | null
          decision_reason?: string | null
          declared_litres?: number
          delivery_note_number?: string
          dispensed_during_litres?: number
          driver_name?: string | null
          finished_at?: string | null
          id?: string
          idempotency_key?: string
          legal_entity_id?: string
          measured_litres?: number
          measurement_status?: string
          ordered_litres?: number | null
          organization_id?: string
          other_inbound_litres?: number
          outbound_during_litres?: number
          product_id?: string
          provenance?: string
          recorded_at?: string
          recorded_by?: string
          returns_during_litres?: number
          safety_exception?: boolean
          started_at?: string | null
          station_id?: string
          status?: string
          supplier_name?: string
          supplier_reference?: string | null
          tank_id?: string
          tanker_registration?: string | null
          unverified_reason?: string | null
          variance_litres?: number
        }
        Relationships: [
          {
            foreignKeyName: "fuel_deliveries_after_reading_id_fkey"
            columns: ["after_reading_id"]
            isOneToOne: false
            referencedRelation: "tank_readings"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "fuel_deliveries_before_reading_id_fkey"
            columns: ["before_reading_id"]
            isOneToOne: false
            referencedRelation: "tank_readings"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "fuel_deliveries_organization_id_legal_entity_id_station_id_fkey"
            columns: ["organization_id", "legal_entity_id", "station_id"]
            isOneToOne: false
            referencedRelation: "stations"
            referencedColumns: ["organization_id", "legal_entity_id", "id"]
          },
          {
            foreignKeyName: "fuel_deliveries_station_id_product_id_tank_id_fkey"
            columns: ["station_id", "product_id", "tank_id"]
            isOneToOne: false
            referencedRelation: "tanks"
            referencedColumns: ["station_id", "product_id", "id"]
          },
        ]
      }
      fuel_prices: {
        Row: {
          compliance_status: string
          created_at: string
          created_by: string
          effective_from: string
          effective_to: string | null
          id: string
          legal_entity_id: string
          organization_id: string
          price_per_litre: number
          product_id: string
          reason: string
          regulatory_schedule_id: string | null
          source_reference: string | null
          station_id: string
        }
        ComputedFields: never
        Insert: {
          compliance_status?: string
          created_at?: string
          created_by: string
          effective_from: string
          effective_to?: string | null
          id?: string
          legal_entity_id: string
          organization_id: string
          price_per_litre: number
          product_id: string
          reason: string
          regulatory_schedule_id?: string | null
          source_reference?: string | null
          station_id: string
        }
        Update: {
          compliance_status?: string
          created_at?: string
          created_by?: string
          effective_from?: string
          effective_to?: string | null
          id?: string
          legal_entity_id?: string
          organization_id?: string
          price_per_litre?: number
          product_id?: string
          reason?: string
          regulatory_schedule_id?: string | null
          source_reference?: string | null
          station_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "fuel_prices_organization_id_legal_entity_id_station_id_fkey"
            columns: ["organization_id", "legal_entity_id", "station_id"]
            isOneToOne: false
            referencedRelation: "stations"
            referencedColumns: ["organization_id", "legal_entity_id", "id"]
          },
          {
            foreignKeyName: "fuel_prices_organization_id_product_id_fkey"
            columns: ["organization_id", "product_id"]
            isOneToOne: false
            referencedRelation: "fuel_products"
            referencedColumns: ["organization_id", "id"]
          },
          {
            foreignKeyName: "fuel_prices_regulatory_schedule_id_fkey"
            columns: ["regulatory_schedule_id"]
            isOneToOne: false
            referencedRelation: "regulatory_price_schedules"
            referencedColumns: ["id"]
          },
        ]
      }
      fuel_products: {
        Row: {
          code: string
          created_at: string
          id: string
          is_active: boolean
          name: string
          organization_id: string
          row_version: number
          unit: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          code: string
          created_at?: string
          id?: string
          is_active?: boolean
          name: string
          organization_id: string
          row_version?: number
          unit?: string
          updated_at?: string
        }
        Update: {
          code?: string
          created_at?: string
          id?: string
          is_active?: boolean
          name?: string
          organization_id?: string
          row_version?: number
          unit?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "fuel_products_organization_id_fkey"
            columns: ["organization_id"]
            isOneToOne: false
            referencedRelation: "organizations"
            referencedColumns: ["id"]
          },
        ]
      }
      inventory_cost_balances: {
        Row: {
          last_movement_date: string | null
          legal_entity_id: string
          organization_id: string
          product_id: string
          quantity: number
          station_id: string
          updated_at: string
          value: number
        }
        ComputedFields: never
        Insert: {
          last_movement_date?: string | null
          legal_entity_id: string
          organization_id: string
          product_id: string
          quantity?: number
          station_id: string
          updated_at?: string
          value?: number
        }
        Update: {
          last_movement_date?: string | null
          legal_entity_id?: string
          organization_id?: string
          product_id?: string
          quantity?: number
          station_id?: string
          updated_at?: string
          value?: number
        }
        Relationships: [
          {
            foreignKeyName: "inventory_cost_balances_organization_id_legal_entity_id_st_fkey"
            columns: ["organization_id", "legal_entity_id", "station_id"]
            isOneToOne: false
            referencedRelation: "stations"
            referencedColumns: ["organization_id", "legal_entity_id", "id"]
          },
          {
            foreignKeyName: "inventory_cost_balances_organization_id_product_id_fkey"
            columns: ["organization_id", "product_id"]
            isOneToOne: false
            referencedRelation: "fuel_products"
            referencedColumns: ["organization_id", "id"]
          },
        ]
      }
      inventory_cost_movements: {
        Row: {
          created_at: string
          created_by: string | null
          event_id: string | null
          id: string
          journal_entry_id: string
          kind: string
          legal_entity_id: string
          movement_date: string
          organization_id: string
          product_id: string
          quantity: number
          quantity_after: number
          reverses_movement_id: string | null
          seq: number
          station_id: string
          unit_cost: number | null
          value: number
          value_after: number
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          created_by?: string | null
          event_id?: string | null
          id?: string
          journal_entry_id: string
          kind: string
          legal_entity_id: string
          movement_date: string
          organization_id: string
          product_id: string
          quantity: number
          quantity_after: number
          reverses_movement_id?: string | null
          seq?: never
          station_id: string
          unit_cost?: number | null
          value: number
          value_after: number
        }
        Update: {
          created_at?: string
          created_by?: string | null
          event_id?: string | null
          id?: string
          journal_entry_id?: string
          kind?: string
          legal_entity_id?: string
          movement_date?: string
          organization_id?: string
          product_id?: string
          quantity?: number
          quantity_after?: number
          reverses_movement_id?: string | null
          seq?: never
          station_id?: string
          unit_cost?: number | null
          value?: number
          value_after?: number
        }
        Relationships: [
          {
            foreignKeyName: "inventory_cost_movements_event_id_fkey"
            columns: ["event_id"]
            isOneToOne: false
            referencedRelation: "pending_posting_events"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "inventory_cost_movements_journal_entry_id_fkey"
            columns: ["journal_entry_id"]
            isOneToOne: false
            referencedRelation: "journal_entries"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "inventory_cost_movements_reverses_movement_id_fkey"
            columns: ["reverses_movement_id"]
            isOneToOne: true
            referencedRelation: "inventory_cost_movements"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "inventory_cost_movements_station_id_product_id_fkey"
            columns: ["station_id", "product_id"]
            isOneToOne: false
            referencedRelation: "inventory_cost_balances"
            referencedColumns: ["station_id", "product_id"]
          },
        ]
      }
      invitations: {
        Row: {
          accepted_at: string | null
          accepted_by: string | null
          created_at: string
          email: string
          expires_at: string
          id: string
          invited_by: string
          legal_entity_id: string | null
          organization_id: string
          revoked_at: string | null
          role_id: string
          station_id: string | null
          token_hash: string
        }
        ComputedFields: never
        Insert: {
          accepted_at?: string | null
          accepted_by?: string | null
          created_at?: string
          email: string
          expires_at: string
          id?: string
          invited_by: string
          legal_entity_id?: string | null
          organization_id: string
          revoked_at?: string | null
          role_id: string
          station_id?: string | null
          token_hash: string
        }
        Update: {
          accepted_at?: string | null
          accepted_by?: string | null
          created_at?: string
          email?: string
          expires_at?: string
          id?: string
          invited_by?: string
          legal_entity_id?: string | null
          organization_id?: string
          revoked_at?: string | null
          role_id?: string
          station_id?: string | null
          token_hash?: string
        }
        Relationships: [
          {
            foreignKeyName: "invitations_organization_id_fkey"
            columns: ["organization_id"]
            isOneToOne: false
            referencedRelation: "organizations"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "invitations_organization_id_legal_entity_id_fkey"
            columns: ["organization_id", "legal_entity_id"]
            isOneToOne: false
            referencedRelation: "legal_entities"
            referencedColumns: ["organization_id", "id"]
          },
          {
            foreignKeyName: "invitations_organization_id_station_id_fkey"
            columns: ["organization_id", "station_id"]
            isOneToOne: false
            referencedRelation: "stations"
            referencedColumns: ["organization_id", "id"]
          },
          {
            foreignKeyName: "invitations_role_id_fkey"
            columns: ["role_id"]
            isOneToOne: false
            referencedRelation: "roles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "invitations_station_in_entity_fkey"
            columns: ["organization_id", "legal_entity_id", "station_id"]
            isOneToOne: false
            referencedRelation: "stations"
            referencedColumns: ["organization_id", "legal_entity_id", "id"]
          },
        ]
      }
      journal_entries: {
        Row: {
          currency_code: string
          description: string
          entry_date: string
          entry_number: number
          id: string
          legal_entity_id: string
          organization_id: string
          period_id: string
          posted_at: string
          posted_by: string | null
          reason: string | null
          reversed_by_entry_id: string | null
          reverses_entry_id: string | null
          source_id: string
          source_type: string
          total_amount: number
        }
        ComputedFields: never
        Insert: {
          currency_code?: string
          description: string
          entry_date: string
          entry_number: number
          id?: string
          legal_entity_id: string
          organization_id: string
          period_id: string
          posted_at?: string
          posted_by?: string | null
          reason?: string | null
          reversed_by_entry_id?: string | null
          reverses_entry_id?: string | null
          source_id: string
          source_type: string
          total_amount: number
        }
        Update: {
          currency_code?: string
          description?: string
          entry_date?: string
          entry_number?: number
          id?: string
          legal_entity_id?: string
          organization_id?: string
          period_id?: string
          posted_at?: string
          posted_by?: string | null
          reason?: string | null
          reversed_by_entry_id?: string | null
          reverses_entry_id?: string | null
          source_id?: string
          source_type?: string
          total_amount?: number
        }
        Relationships: [
          {
            foreignKeyName: "journal_entries_entity_period_fkey"
            columns: ["legal_entity_id", "period_id"]
            isOneToOne: false
            referencedRelation: "accounting_periods"
            referencedColumns: ["legal_entity_id", "id"]
          },
          {
            foreignKeyName: "journal_entries_entity_reverses_fkey"
            columns: ["legal_entity_id", "reverses_entry_id"]
            isOneToOne: false
            referencedRelation: "journal_entries"
            referencedColumns: ["legal_entity_id", "id"]
          },
          {
            foreignKeyName: "journal_entries_organization_id_fkey"
            columns: ["organization_id"]
            isOneToOne: false
            referencedRelation: "organizations"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "journal_entries_organization_id_legal_entity_id_fkey"
            columns: ["organization_id", "legal_entity_id"]
            isOneToOne: false
            referencedRelation: "legal_entities"
            referencedColumns: ["organization_id", "id"]
          },
          {
            foreignKeyName: "journal_entries_period_id_fkey"
            columns: ["period_id"]
            isOneToOne: false
            referencedRelation: "accounting_periods"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "journal_entries_reversed_by_entry_id_fkey"
            columns: ["reversed_by_entry_id"]
            isOneToOne: false
            referencedRelation: "journal_entries"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "journal_entries_reverses_entry_id_fkey"
            columns: ["reverses_entry_id"]
            isOneToOne: false
            referencedRelation: "journal_entries"
            referencedColumns: ["id"]
          },
        ]
      }
      journal_lines: {
        Row: {
          account_id: string
          credit: number
          debit: number
          entry_date: string
          id: string
          journal_entry_id: string
          legal_entity_id: string
          line_no: number
          memo: string | null
          organization_id: string
          product_id: string | null
          quantity: number | null
          station_id: string | null
        }
        ComputedFields: never
        Insert: {
          account_id: string
          credit?: number
          debit?: number
          entry_date: string
          id?: string
          journal_entry_id: string
          legal_entity_id: string
          line_no: number
          memo?: string | null
          organization_id: string
          product_id?: string | null
          quantity?: number | null
          station_id?: string | null
        }
        Update: {
          account_id?: string
          credit?: number
          debit?: number
          entry_date?: string
          id?: string
          journal_entry_id?: string
          legal_entity_id?: string
          line_no?: number
          memo?: string | null
          organization_id?: string
          product_id?: string | null
          quantity?: number | null
          station_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "journal_lines_entity_station_fkey"
            columns: ["legal_entity_id", "station_id"]
            isOneToOne: false
            referencedRelation: "stations"
            referencedColumns: ["legal_entity_id", "id"]
          },
          {
            foreignKeyName: "journal_lines_legal_entity_id_account_id_fkey"
            columns: ["legal_entity_id", "account_id"]
            isOneToOne: false
            referencedRelation: "chart_of_accounts"
            referencedColumns: ["legal_entity_id", "id"]
          },
          {
            foreignKeyName: "journal_lines_legal_entity_id_journal_entry_id_fkey"
            columns: ["legal_entity_id", "journal_entry_id"]
            isOneToOne: false
            referencedRelation: "journal_entries"
            referencedColumns: ["legal_entity_id", "id"]
          },
          {
            foreignKeyName: "journal_lines_org_entity_fkey"
            columns: ["organization_id", "legal_entity_id"]
            isOneToOne: false
            referencedRelation: "legal_entities"
            referencedColumns: ["organization_id", "id"]
          },
          {
            foreignKeyName: "journal_lines_organization_id_fkey"
            columns: ["organization_id"]
            isOneToOne: false
            referencedRelation: "organizations"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "journal_lines_organization_id_product_id_fkey"
            columns: ["organization_id", "product_id"]
            isOneToOne: false
            referencedRelation: "fuel_products"
            referencedColumns: ["organization_id", "id"]
          },
          {
            foreignKeyName: "journal_lines_organization_id_station_id_fkey"
            columns: ["organization_id", "station_id"]
            isOneToOne: false
            referencedRelation: "stations"
            referencedColumns: ["organization_id", "id"]
          },
        ]
      }
      legal_entities: {
        Row: {
          created_at: string
          currency_code: string
          id: string
          name: string
          organization_id: string
          registration_number: string | null
          status: string
          tax_identification_number: string | null
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          currency_code?: string
          id?: string
          name: string
          organization_id: string
          registration_number?: string | null
          status?: string
          tax_identification_number?: string | null
          updated_at?: string
        }
        Update: {
          created_at?: string
          currency_code?: string
          id?: string
          name?: string
          organization_id?: string
          registration_number?: string | null
          status?: string
          tax_identification_number?: string | null
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "legal_entities_organization_id_fkey"
            columns: ["organization_id"]
            isOneToOne: false
            referencedRelation: "organizations"
            referencedColumns: ["id"]
          },
        ]
      }
      member_roles: {
        Row: {
          created_at: string
          granted_by: string | null
          id: string
          legal_entity_id: string | null
          member_id: string
          organization_id: string
          role_id: string
          station_id: string | null
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          granted_by?: string | null
          id?: string
          legal_entity_id?: string | null
          member_id: string
          organization_id: string
          role_id: string
          station_id?: string | null
        }
        Update: {
          created_at?: string
          granted_by?: string | null
          id?: string
          legal_entity_id?: string | null
          member_id?: string
          organization_id?: string
          role_id?: string
          station_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "member_roles_organization_id_fkey"
            columns: ["organization_id"]
            isOneToOne: false
            referencedRelation: "organizations"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "member_roles_organization_id_legal_entity_id_fkey"
            columns: ["organization_id", "legal_entity_id"]
            isOneToOne: false
            referencedRelation: "legal_entities"
            referencedColumns: ["organization_id", "id"]
          },
          {
            foreignKeyName: "member_roles_organization_id_member_id_fkey"
            columns: ["organization_id", "member_id"]
            isOneToOne: false
            referencedRelation: "organization_members"
            referencedColumns: ["organization_id", "id"]
          },
          {
            foreignKeyName: "member_roles_organization_id_station_id_fkey"
            columns: ["organization_id", "station_id"]
            isOneToOne: false
            referencedRelation: "stations"
            referencedColumns: ["organization_id", "id"]
          },
          {
            foreignKeyName: "member_roles_role_id_fkey"
            columns: ["role_id"]
            isOneToOne: false
            referencedRelation: "roles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "member_roles_station_in_entity_fkey"
            columns: ["organization_id", "legal_entity_id", "station_id"]
            isOneToOne: false
            referencedRelation: "stations"
            referencedColumns: ["organization_id", "legal_entity_id", "id"]
          },
        ]
      }
      meter_events: {
        Row: {
          created_at: string
          created_by: string
          decided_at: string | null
          decided_by: string | null
          decision_reason: string | null
          event_type: string
          id: string
          idempotency_key: string
          legal_entity_id: string
          new_reading: number
          nozzle_id: string
          occurred_at: string
          organization_id: string
          previous_reading: number | null
          provenance: string
          reason: string
          reference: string | null
          station_id: string
          status: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          created_by: string
          decided_at?: string | null
          decided_by?: string | null
          decision_reason?: string | null
          event_type: string
          id?: string
          idempotency_key: string
          legal_entity_id: string
          new_reading: number
          nozzle_id: string
          occurred_at: string
          organization_id: string
          previous_reading?: number | null
          provenance?: string
          reason: string
          reference?: string | null
          station_id: string
          status?: string
        }
        Update: {
          created_at?: string
          created_by?: string
          decided_at?: string | null
          decided_by?: string | null
          decision_reason?: string | null
          event_type?: string
          id?: string
          idempotency_key?: string
          legal_entity_id?: string
          new_reading?: number
          nozzle_id?: string
          occurred_at?: string
          organization_id?: string
          previous_reading?: number | null
          provenance?: string
          reason?: string
          reference?: string | null
          station_id?: string
          status?: string
        }
        Relationships: [
          {
            foreignKeyName: "meter_events_organization_id_legal_entity_id_station_id_fkey"
            columns: ["organization_id", "legal_entity_id", "station_id"]
            isOneToOne: false
            referencedRelation: "stations"
            referencedColumns: ["organization_id", "legal_entity_id", "id"]
          },
          {
            foreignKeyName: "meter_events_station_id_nozzle_id_fkey"
            columns: ["station_id", "nozzle_id"]
            isOneToOne: false
            referencedRelation: "nozzles"
            referencedColumns: ["station_id", "id"]
          },
        ]
      }
      non_sale_dispensing: {
        Row: {
          authorized_by_name: string
          id: string
          idempotency_key: string
          kind: string
          legal_entity_id: string
          litres: number
          nozzle_id: string
          occurred_at: string
          organization_id: string
          provenance: string
          reason: string
          recorded_at: string
          recorded_by: string | null
          returned_to_tank_id: string | null
          shift_id: string
          station_id: string
          void_reason: string | null
          voided_at: string | null
          voided_by: string | null
        }
        ComputedFields: never
        Insert: {
          authorized_by_name: string
          id?: string
          idempotency_key: string
          kind: string
          legal_entity_id: string
          litres: number
          nozzle_id: string
          occurred_at: string
          organization_id: string
          provenance?: string
          reason: string
          recorded_at?: string
          recorded_by?: string | null
          returned_to_tank_id?: string | null
          shift_id: string
          station_id: string
          void_reason?: string | null
          voided_at?: string | null
          voided_by?: string | null
        }
        Update: {
          authorized_by_name?: string
          id?: string
          idempotency_key?: string
          kind?: string
          legal_entity_id?: string
          litres?: number
          nozzle_id?: string
          occurred_at?: string
          organization_id?: string
          provenance?: string
          reason?: string
          recorded_at?: string
          recorded_by?: string | null
          returned_to_tank_id?: string | null
          shift_id?: string
          station_id?: string
          void_reason?: string | null
          voided_at?: string | null
          voided_by?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "non_sale_dispensing_organization_id_legal_entity_id_statio_fkey"
            columns: ["organization_id", "legal_entity_id", "station_id"]
            isOneToOne: false
            referencedRelation: "stations"
            referencedColumns: ["organization_id", "legal_entity_id", "id"]
          },
          {
            foreignKeyName: "non_sale_dispensing_shift_id_nozzle_id_fkey"
            columns: ["shift_id", "nozzle_id"]
            isOneToOne: false
            referencedRelation: "shift_nozzles"
            referencedColumns: ["shift_id", "nozzle_id"]
          },
          {
            foreignKeyName: "non_sale_dispensing_station_id_returned_to_tank_id_fkey"
            columns: ["station_id", "returned_to_tank_id"]
            isOneToOne: false
            referencedRelation: "tanks"
            referencedColumns: ["station_id", "id"]
          },
        ]
      }
      nozzle_tank_assignments: {
        Row: {
          allocation_pct: number
          created_at: string
          created_by: string | null
          effective_from: string
          effective_to: string | null
          id: string
          nozzle_id: string
          organization_id: string
          product_id: string
          station_id: string
          tank_id: string
        }
        ComputedFields: never
        Insert: {
          allocation_pct?: number
          created_at?: string
          created_by?: string | null
          effective_from: string
          effective_to?: string | null
          id?: string
          nozzle_id: string
          organization_id: string
          product_id: string
          station_id: string
          tank_id: string
        }
        Update: {
          allocation_pct?: number
          created_at?: string
          created_by?: string | null
          effective_from?: string
          effective_to?: string | null
          id?: string
          nozzle_id?: string
          organization_id?: string
          product_id?: string
          station_id?: string
          tank_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "nozzle_tank_assignments_station_id_product_id_nozzle_id_fkey"
            columns: ["station_id", "product_id", "nozzle_id"]
            isOneToOne: false
            referencedRelation: "nozzles"
            referencedColumns: ["station_id", "product_id", "id"]
          },
          {
            foreignKeyName: "nozzle_tank_assignments_station_id_product_id_tank_id_fkey"
            columns: ["station_id", "product_id", "tank_id"]
            isOneToOne: false
            referencedRelation: "tanks"
            referencedColumns: ["station_id", "product_id", "id"]
          },
        ]
      }
      nozzles: {
        Row: {
          code: string
          created_at: string
          created_by: string | null
          id: string
          legal_entity_id: string
          meter_decimals: number
          meter_identifier: string | null
          organization_id: string
          product_id: string
          pump_id: string
          rollover_modulus: number | null
          row_version: number
          station_id: string
          status: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          code: string
          created_at?: string
          created_by?: string | null
          id?: string
          legal_entity_id: string
          meter_decimals?: number
          meter_identifier?: string | null
          organization_id: string
          product_id: string
          pump_id: string
          rollover_modulus?: number | null
          row_version?: number
          station_id: string
          status?: string
          updated_at?: string
        }
        Update: {
          code?: string
          created_at?: string
          created_by?: string | null
          id?: string
          legal_entity_id?: string
          meter_decimals?: number
          meter_identifier?: string | null
          organization_id?: string
          product_id?: string
          pump_id?: string
          rollover_modulus?: number | null
          row_version?: number
          station_id?: string
          status?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "nozzles_organization_id_legal_entity_id_station_id_fkey"
            columns: ["organization_id", "legal_entity_id", "station_id"]
            isOneToOne: false
            referencedRelation: "stations"
            referencedColumns: ["organization_id", "legal_entity_id", "id"]
          },
          {
            foreignKeyName: "nozzles_organization_id_product_id_fkey"
            columns: ["organization_id", "product_id"]
            isOneToOne: false
            referencedRelation: "fuel_products"
            referencedColumns: ["organization_id", "id"]
          },
          {
            foreignKeyName: "nozzles_station_id_pump_id_fkey"
            columns: ["station_id", "pump_id"]
            isOneToOne: false
            referencedRelation: "pumps"
            referencedColumns: ["station_id", "id"]
          },
        ]
      }
      operational_incidents: {
        Row: {
          description: string
          id: string
          idempotency_key: string
          kind: string
          legal_entity_id: string
          occurred_at: string
          organization_id: string
          recorded_at: string
          recorded_by: string | null
          severity: string
          shift_id: string | null
          station_id: string
        }
        ComputedFields: never
        Insert: {
          description: string
          id?: string
          idempotency_key: string
          kind: string
          legal_entity_id: string
          occurred_at: string
          organization_id: string
          recorded_at?: string
          recorded_by?: string | null
          severity: string
          shift_id?: string | null
          station_id: string
        }
        Update: {
          description?: string
          id?: string
          idempotency_key?: string
          kind?: string
          legal_entity_id?: string
          occurred_at?: string
          organization_id?: string
          recorded_at?: string
          recorded_by?: string | null
          severity?: string
          shift_id?: string | null
          station_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "operational_incidents_organization_id_legal_entity_id_stat_fkey"
            columns: ["organization_id", "legal_entity_id", "station_id"]
            isOneToOne: false
            referencedRelation: "stations"
            referencedColumns: ["organization_id", "legal_entity_id", "id"]
          },
          {
            foreignKeyName: "operational_incidents_shift_id_fkey"
            columns: ["shift_id"]
            isOneToOne: false
            referencedRelation: "shifts"
            referencedColumns: ["id"]
          },
        ]
      }
      organization_members: {
        Row: {
          created_at: string
          id: string
          organization_id: string
          status: string
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          id?: string
          organization_id: string
          status?: string
          updated_at?: string
          user_id: string
        }
        Update: {
          created_at?: string
          id?: string
          organization_id?: string
          status?: string
          updated_at?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "organization_members_organization_id_fkey"
            columns: ["organization_id"]
            isOneToOne: false
            referencedRelation: "organizations"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "organization_members_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      organizations: {
        Row: {
          country_code: string
          created_at: string
          created_by: string | null
          currency_code: string
          default_locale: string
          id: string
          is_demo: boolean
          name: string
          station_limit: number | null
          status: string
          suspended_at: string | null
          suspended_reason: string | null
          timezone: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          country_code?: string
          created_at?: string
          created_by?: string | null
          currency_code?: string
          default_locale?: string
          id?: string
          is_demo?: boolean
          name: string
          station_limit?: number | null
          status?: string
          suspended_at?: string | null
          suspended_reason?: string | null
          timezone?: string
          updated_at?: string
        }
        Update: {
          country_code?: string
          created_at?: string
          created_by?: string | null
          currency_code?: string
          default_locale?: string
          id?: string
          is_demo?: boolean
          name?: string
          station_limit?: number | null
          status?: string
          suspended_at?: string | null
          suspended_reason?: string | null
          timezone?: string
          updated_at?: string
        }
        Relationships: []
      }
      parties: {
        Row: {
          created_at: string
          created_by: string | null
          email: string | null
          id: string
          is_active: boolean
          kind: string
          legal_entity_id: string
          name: string
          organization_id: string
          payment_terms_days: number
          phone: string | null
          tax_identification_number: string | null
          updated_at: string
          updated_by: string | null
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          created_by?: string | null
          email?: string | null
          id?: string
          is_active?: boolean
          kind: string
          legal_entity_id: string
          name: string
          organization_id: string
          payment_terms_days?: number
          phone?: string | null
          tax_identification_number?: string | null
          updated_at?: string
          updated_by?: string | null
        }
        Update: {
          created_at?: string
          created_by?: string | null
          email?: string | null
          id?: string
          is_active?: boolean
          kind?: string
          legal_entity_id?: string
          name?: string
          organization_id?: string
          payment_terms_days?: number
          phone?: string | null
          tax_identification_number?: string | null
          updated_at?: string
          updated_by?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "parties_organization_id_legal_entity_id_fkey"
            columns: ["organization_id", "legal_entity_id"]
            isOneToOne: false
            referencedRelation: "legal_entities"
            referencedColumns: ["organization_id", "id"]
          },
        ]
      }
      party_allocations: {
        Row: {
          allocated_on: string
          amount: number
          created_at: string
          created_by: string | null
          credit_document_id: string
          id: string
          invoice_document_id: string
          legal_entity_id: string
          organization_id: string
          voided_at: string | null
        }
        ComputedFields: never
        Insert: {
          allocated_on: string
          amount: number
          created_at?: string
          created_by?: string | null
          credit_document_id: string
          id?: string
          invoice_document_id: string
          legal_entity_id: string
          organization_id: string
          voided_at?: string | null
        }
        Update: {
          allocated_on?: string
          amount?: number
          created_at?: string
          created_by?: string | null
          credit_document_id?: string
          id?: string
          invoice_document_id?: string
          legal_entity_id?: string
          organization_id?: string
          voided_at?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "party_allocations_legal_entity_id_credit_document_id_fkey"
            columns: ["legal_entity_id", "credit_document_id"]
            isOneToOne: false
            referencedRelation: "party_documents"
            referencedColumns: ["legal_entity_id", "id"]
          },
          {
            foreignKeyName: "party_allocations_legal_entity_id_invoice_document_id_fkey"
            columns: ["legal_entity_id", "invoice_document_id"]
            isOneToOne: false
            referencedRelation: "party_documents"
            referencedColumns: ["legal_entity_id", "id"]
          },
          {
            foreignKeyName: "party_allocations_organization_id_legal_entity_id_fkey"
            columns: ["organization_id", "legal_entity_id"]
            isOneToOne: false
            referencedRelation: "legal_entities"
            referencedColumns: ["organization_id", "id"]
          },
        ]
      }
      party_documents: {
        Row: {
          amount: number
          counter_account_id: string | null
          created_at: string
          created_by: string
          decided_reason: string | null
          description: string
          doc_date: string
          doc_type: string
          due_date: string | null
          financial_account_id: string | null
          id: string
          idempotency_key: string
          journal_entry_id: string | null
          legal_entity_id: string
          number: string | null
          organization_id: string
          party_id: string
          pending_allocations: Json | null
          posted_at: string | null
          posted_by: string | null
          reversal_journal_entry_id: string | null
          reversal_reason: string | null
          reversed_at: string | null
          reversed_by: string | null
          side: string
          source_expense_id: string | null
          station_id: string | null
          status: string
          tax_amount: number
          tax_code_id: string | null
        }
        ComputedFields: never
        Insert: {
          amount: number
          counter_account_id?: string | null
          created_at?: string
          created_by: string
          decided_reason?: string | null
          description: string
          doc_date: string
          doc_type: string
          due_date?: string | null
          financial_account_id?: string | null
          id?: string
          idempotency_key: string
          journal_entry_id?: string | null
          legal_entity_id: string
          number?: string | null
          organization_id: string
          party_id: string
          pending_allocations?: Json | null
          posted_at?: string | null
          posted_by?: string | null
          reversal_journal_entry_id?: string | null
          reversal_reason?: string | null
          reversed_at?: string | null
          reversed_by?: string | null
          side: string
          source_expense_id?: string | null
          station_id?: string | null
          status: string
          tax_amount?: number
          tax_code_id?: string | null
        }
        Update: {
          amount?: number
          counter_account_id?: string | null
          created_at?: string
          created_by?: string
          decided_reason?: string | null
          description?: string
          doc_date?: string
          doc_type?: string
          due_date?: string | null
          financial_account_id?: string | null
          id?: string
          idempotency_key?: string
          journal_entry_id?: string | null
          legal_entity_id?: string
          number?: string | null
          organization_id?: string
          party_id?: string
          pending_allocations?: Json | null
          posted_at?: string | null
          posted_by?: string | null
          reversal_journal_entry_id?: string | null
          reversal_reason?: string | null
          reversed_at?: string | null
          reversed_by?: string | null
          side?: string
          source_expense_id?: string | null
          station_id?: string | null
          status?: string
          tax_amount?: number
          tax_code_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "party_documents_journal_entry_id_fkey"
            columns: ["journal_entry_id"]
            isOneToOne: false
            referencedRelation: "journal_entries"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "party_documents_legal_entity_id_counter_account_id_fkey"
            columns: ["legal_entity_id", "counter_account_id"]
            isOneToOne: false
            referencedRelation: "chart_of_accounts"
            referencedColumns: ["legal_entity_id", "id"]
          },
          {
            foreignKeyName: "party_documents_legal_entity_id_financial_account_id_fkey"
            columns: ["legal_entity_id", "financial_account_id"]
            isOneToOne: false
            referencedRelation: "financial_accounts"
            referencedColumns: ["legal_entity_id", "id"]
          },
          {
            foreignKeyName: "party_documents_legal_entity_id_party_id_fkey"
            columns: ["legal_entity_id", "party_id"]
            isOneToOne: false
            referencedRelation: "parties"
            referencedColumns: ["legal_entity_id", "id"]
          },
          {
            foreignKeyName: "party_documents_legal_entity_id_tax_code_id_fkey"
            columns: ["legal_entity_id", "tax_code_id"]
            isOneToOne: false
            referencedRelation: "tax_codes"
            referencedColumns: ["legal_entity_id", "id"]
          },
          {
            foreignKeyName: "party_documents_organization_id_legal_entity_id_fkey"
            columns: ["organization_id", "legal_entity_id"]
            isOneToOne: false
            referencedRelation: "legal_entities"
            referencedColumns: ["organization_id", "id"]
          },
          {
            foreignKeyName: "party_documents_organization_id_legal_entity_id_station_id_fkey"
            columns: ["organization_id", "legal_entity_id", "station_id"]
            isOneToOne: false
            referencedRelation: "stations"
            referencedColumns: ["organization_id", "legal_entity_id", "id"]
          },
          {
            foreignKeyName: "party_documents_reversal_journal_entry_id_fkey"
            columns: ["reversal_journal_entry_id"]
            isOneToOne: false
            referencedRelation: "journal_entries"
            referencedColumns: ["id"]
          },
        ]
      }
      pending_posting_events: {
        Row: {
          business_date: string
          created_at: string
          created_by: string | null
          event_type: string
          id: string
          journal_entry_id: string | null
          legal_entity_id: string
          organization_id: string
          payload: NonNullable<Json>
          posted_at: string | null
          posted_by: string | null
          posting_attempt: number
          posting_input: Json | null
          posting_note: string | null
          queue_no: number
          reversal_journal_entry_id: string | null
          reversal_reason: string | null
          reversed_at: string | null
          reversed_by: string | null
          source_id: string
          source_ref: string
          source_type: string
          station_id: string
          status: string
          superseded_at: string | null
          superseded_reason: string | null
        }
        ComputedFields: never
        Insert: {
          business_date: string
          created_at?: string
          created_by?: string | null
          event_type: string
          id?: string
          journal_entry_id?: string | null
          legal_entity_id: string
          organization_id: string
          payload: NonNullable<Json>
          posted_at?: string | null
          posted_by?: string | null
          posting_attempt?: number
          posting_input?: Json | null
          posting_note?: string | null
          queue_no?: never
          reversal_journal_entry_id?: string | null
          reversal_reason?: string | null
          reversed_at?: string | null
          reversed_by?: string | null
          source_id: string
          source_ref: string
          source_type: string
          station_id: string
          status?: string
          superseded_at?: string | null
          superseded_reason?: string | null
        }
        Update: {
          business_date?: string
          created_at?: string
          created_by?: string | null
          event_type?: string
          id?: string
          journal_entry_id?: string | null
          legal_entity_id?: string
          organization_id?: string
          payload?: NonNullable<Json>
          posted_at?: string | null
          posted_by?: string | null
          posting_attempt?: number
          posting_input?: Json | null
          posting_note?: string | null
          queue_no?: never
          reversal_journal_entry_id?: string | null
          reversal_reason?: string | null
          reversed_at?: string | null
          reversed_by?: string | null
          source_id?: string
          source_ref?: string
          source_type?: string
          station_id?: string
          status?: string
          superseded_at?: string | null
          superseded_reason?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "pending_posting_events_journal_entry_id_fkey"
            columns: ["journal_entry_id"]
            isOneToOne: false
            referencedRelation: "journal_entries"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "pending_posting_events_organization_id_legal_entity_id_sta_fkey"
            columns: ["organization_id", "legal_entity_id", "station_id"]
            isOneToOne: false
            referencedRelation: "stations"
            referencedColumns: ["organization_id", "legal_entity_id", "id"]
          },
          {
            foreignKeyName: "pending_posting_events_reversal_journal_entry_id_fkey"
            columns: ["reversal_journal_entry_id"]
            isOneToOne: false
            referencedRelation: "journal_entries"
            referencedColumns: ["id"]
          },
        ]
      }
      permissions: {
        Row: {
          action: string
          key: string
          module: string
        }
        ComputedFields: never
        Insert: {
          action: string
          key: string
          module: string
        }
        Update: {
          action?: string
          key?: string
          module?: string
        }
        Relationships: []
      }
      platform_admin_grants: {
        Row: {
          created_at: string
          email: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          email: string
        }
        Update: {
          created_at?: string
          email?: string
        }
        Relationships: []
      }
      platform_admins: {
        Row: {
          created_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          user_id: string
        }
        Update: {
          created_at?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "platform_admins_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: true
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      platform_invoices: {
        Row: {
          amount: number
          created_at: string
          currency_code: string
          due_date: string
          id: string
          invoice_no: string
          issued_by: string
          note: string | null
          organization_id: string
          period_end: string
          period_start: string
          plan_name: string
          station_count: number
          status: string
          unit_price: number
          void_reason: string | null
          voided_at: string | null
          voided_by: string | null
        }
        ComputedFields: never
        Insert: {
          amount: number
          created_at?: string
          currency_code?: string
          due_date: string
          id?: string
          invoice_no: string
          issued_by: string
          note?: string | null
          organization_id: string
          period_end: string
          period_start: string
          plan_name?: string
          station_count: number
          status?: string
          unit_price: number
          void_reason?: string | null
          voided_at?: string | null
          voided_by?: string | null
        }
        Update: {
          amount?: number
          created_at?: string
          currency_code?: string
          due_date?: string
          id?: string
          invoice_no?: string
          issued_by?: string
          note?: string | null
          organization_id?: string
          period_end?: string
          period_start?: string
          plan_name?: string
          station_count?: number
          status?: string
          unit_price?: number
          void_reason?: string | null
          voided_at?: string | null
          voided_by?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "platform_invoices_organization_id_fkey"
            columns: ["organization_id"]
            isOneToOne: false
            referencedRelation: "organizations"
            referencedColumns: ["id"]
          },
        ]
      }
      platform_payments: {
        Row: {
          amount: number
          created_at: string
          id: string
          invoice_id: string
          method: string
          organization_id: string
          paid_on: string
          recorded_by: string
          reference: string
        }
        ComputedFields: never
        Insert: {
          amount: number
          created_at?: string
          id?: string
          invoice_id: string
          method: string
          organization_id: string
          paid_on: string
          recorded_by: string
          reference: string
        }
        Update: {
          amount?: number
          created_at?: string
          id?: string
          invoice_id?: string
          method?: string
          organization_id?: string
          paid_on?: string
          recorded_by?: string
          reference?: string
        }
        Relationships: [
          {
            foreignKeyName: "platform_payments_invoice_id_fkey"
            columns: ["invoice_id"]
            isOneToOne: false
            referencedRelation: "platform_invoices"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "platform_payments_organization_id_fkey"
            columns: ["organization_id"]
            isOneToOne: false
            referencedRelation: "organizations"
            referencedColumns: ["id"]
          },
        ]
      }
      platform_price_caps: {
        Row: {
          cap_price: number
          country_code: string
          created_at: string
          currency_code: string
          effective_from: string
          effective_to: string | null
          entered_by: string
          id: string
          product_code: string
          region: string
          source_reference: string
          withdrawn_at: string | null
          withdrawn_by: string | null
          withdrawn_reason: string | null
        }
        ComputedFields: never
        Insert: {
          cap_price: number
          country_code?: string
          created_at?: string
          currency_code?: string
          effective_from: string
          effective_to?: string | null
          entered_by: string
          id?: string
          product_code: string
          region: string
          source_reference: string
          withdrawn_at?: string | null
          withdrawn_by?: string | null
          withdrawn_reason?: string | null
        }
        Update: {
          cap_price?: number
          country_code?: string
          created_at?: string
          currency_code?: string
          effective_from?: string
          effective_to?: string | null
          entered_by?: string
          id?: string
          product_code?: string
          region?: string
          source_reference?: string
          withdrawn_at?: string | null
          withdrawn_by?: string | null
          withdrawn_reason?: string | null
        }
        Relationships: []
      }
      posting_events: {
        Row: {
          created_at: string
          id: string
          journal_entry_id: string
          legal_entity_id: string
          organization_id: string
          source_id: string
          source_type: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          id?: string
          journal_entry_id: string
          legal_entity_id: string
          organization_id: string
          source_id: string
          source_type: string
        }
        Update: {
          created_at?: string
          id?: string
          journal_entry_id?: string
          legal_entity_id?: string
          organization_id?: string
          source_id?: string
          source_type?: string
        }
        Relationships: [
          {
            foreignKeyName: "posting_events_entity_entry_fkey"
            columns: ["legal_entity_id", "journal_entry_id"]
            isOneToOne: false
            referencedRelation: "journal_entries"
            referencedColumns: ["legal_entity_id", "id"]
          },
          {
            foreignKeyName: "posting_events_journal_entry_id_fkey"
            columns: ["journal_entry_id"]
            isOneToOne: false
            referencedRelation: "journal_entries"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "posting_events_organization_id_fkey"
            columns: ["organization_id"]
            isOneToOne: false
            referencedRelation: "organizations"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "posting_events_organization_id_legal_entity_id_fkey"
            columns: ["organization_id", "legal_entity_id"]
            isOneToOne: false
            referencedRelation: "legal_entities"
            referencedColumns: ["organization_id", "id"]
          },
        ]
      }
      profiles: {
        Row: {
          created_at: string
          email: string
          email_verified: boolean
          full_name: string
          id: string
          is_suspended: boolean
          locale: string
          phone: string | null
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          email: string
          email_verified?: boolean
          full_name?: string
          id: string
          is_suspended?: boolean
          locale?: string
          phone?: string | null
          updated_at?: string
        }
        Update: {
          created_at?: string
          email?: string
          email_verified?: boolean
          full_name?: string
          id?: string
          is_suspended?: boolean
          locale?: string
          phone?: string | null
          updated_at?: string
        }
        Relationships: []
      }
      pump_readings: {
        Row: {
          carried_from: string | null
          fuel_price_id: string | null
          id: string
          kind: string
          legal_entity_id: string
          nozzle_id: string
          organization_id: string
          provenance: string
          reading: number
          recorded_at: string
          recorded_by: string | null
          shift_id: string
          station_id: string
          taken_at: string
        }
        ComputedFields: never
        Insert: {
          carried_from?: string | null
          fuel_price_id?: string | null
          id?: string
          kind: string
          legal_entity_id: string
          nozzle_id: string
          organization_id: string
          provenance?: string
          reading: number
          recorded_at?: string
          recorded_by?: string | null
          shift_id: string
          station_id: string
          taken_at: string
        }
        Update: {
          carried_from?: string | null
          fuel_price_id?: string | null
          id?: string
          kind?: string
          legal_entity_id?: string
          nozzle_id?: string
          organization_id?: string
          provenance?: string
          reading?: number
          recorded_at?: string
          recorded_by?: string | null
          shift_id?: string
          station_id?: string
          taken_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "pump_readings_fuel_price_id_fkey"
            columns: ["fuel_price_id"]
            isOneToOne: false
            referencedRelation: "fuel_prices"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "pump_readings_organization_id_legal_entity_id_station_id_fkey"
            columns: ["organization_id", "legal_entity_id", "station_id"]
            isOneToOne: false
            referencedRelation: "stations"
            referencedColumns: ["organization_id", "legal_entity_id", "id"]
          },
          {
            foreignKeyName: "pump_readings_shift_id_nozzle_id_fkey"
            columns: ["shift_id", "nozzle_id"]
            isOneToOne: false
            referencedRelation: "shift_nozzles"
            referencedColumns: ["shift_id", "nozzle_id"]
          },
        ]
      }
      pumps: {
        Row: {
          code: string
          created_at: string
          created_by: string | null
          id: string
          legal_entity_id: string
          make_model: string | null
          name: string
          organization_id: string
          row_version: number
          serial_number: string | null
          station_id: string
          status: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          code: string
          created_at?: string
          created_by?: string | null
          id?: string
          legal_entity_id: string
          make_model?: string | null
          name?: string
          organization_id: string
          row_version?: number
          serial_number?: string | null
          station_id: string
          status?: string
          updated_at?: string
        }
        Update: {
          code?: string
          created_at?: string
          created_by?: string | null
          id?: string
          legal_entity_id?: string
          make_model?: string | null
          name?: string
          organization_id?: string
          row_version?: number
          serial_number?: string | null
          station_id?: string
          status?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "pumps_organization_id_legal_entity_id_station_id_fkey"
            columns: ["organization_id", "legal_entity_id", "station_id"]
            isOneToOne: false
            referencedRelation: "stations"
            referencedColumns: ["organization_id", "legal_entity_id", "id"]
          },
        ]
      }
      reconciliation_results: {
        Row: {
          actual: number | null
          denominator: number | null
          expected: number | null
          id: string
          note: string | null
          organization_id: string
          run_id: string
          source: string
          station_id: string
          status: string
          tank_id: string | null
          tolerance: number | null
          unit: string
          variance: number | null
          variance_pct: number | null
          verification: string
        }
        ComputedFields: never
        Insert: {
          actual?: number | null
          denominator?: number | null
          expected?: number | null
          id?: string
          note?: string | null
          organization_id: string
          run_id: string
          source: string
          station_id: string
          status: string
          tank_id?: string | null
          tolerance?: number | null
          unit: string
          variance?: number | null
          variance_pct?: number | null
          verification: string
        }
        Update: {
          actual?: number | null
          denominator?: number | null
          expected?: number | null
          id?: string
          note?: string | null
          organization_id?: string
          run_id?: string
          source?: string
          station_id?: string
          status?: string
          tank_id?: string | null
          tolerance?: number | null
          unit?: string
          variance?: number | null
          variance_pct?: number | null
          verification?: string
        }
        Relationships: [
          {
            foreignKeyName: "reconciliation_results_station_id_run_id_fkey"
            columns: ["station_id", "run_id"]
            isOneToOne: false
            referencedRelation: "reconciliation_runs"
            referencedColumns: ["station_id", "id"]
          },
          {
            foreignKeyName: "reconciliation_results_tank_id_fkey"
            columns: ["tank_id"]
            isOneToOne: false
            referencedRelation: "tanks"
            referencedColumns: ["id"]
          },
        ]
      }
      reconciliation_runs: {
        Row: {
          business_date: string
          computed_at: string
          computed_by: string | null
          formula_version: string
          id: string
          is_current: boolean
          legal_entity_id: string
          organization_id: string
          overall_status: string
          report_version: number
          result: NonNullable<Json>
          run_version: number
          shift_id: string
          station_id: string
        }
        ComputedFields: never
        Insert: {
          business_date: string
          computed_at?: string
          computed_by?: string | null
          formula_version: string
          id?: string
          is_current?: boolean
          legal_entity_id: string
          organization_id: string
          overall_status: string
          report_version: number
          result: NonNullable<Json>
          run_version: number
          shift_id: string
          station_id: string
        }
        Update: {
          business_date?: string
          computed_at?: string
          computed_by?: string | null
          formula_version?: string
          id?: string
          is_current?: boolean
          legal_entity_id?: string
          organization_id?: string
          overall_status?: string
          report_version?: number
          result?: NonNullable<Json>
          run_version?: number
          shift_id?: string
          station_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "reconciliation_runs_organization_id_legal_entity_id_statio_fkey"
            columns: ["organization_id", "legal_entity_id", "station_id"]
            isOneToOne: false
            referencedRelation: "stations"
            referencedColumns: ["organization_id", "legal_entity_id", "id"]
          },
          {
            foreignKeyName: "reconciliation_runs_station_id_shift_id_fkey"
            columns: ["station_id", "shift_id"]
            isOneToOne: false
            referencedRelation: "shifts"
            referencedColumns: ["station_id", "id"]
          },
        ]
      }
      regulatory_price_schedules: {
        Row: {
          cap_price: number
          created_at: string
          created_by: string
          effective_from: string
          effective_to: string | null
          id: string
          organization_id: string
          product_id: string
          region: string | null
          source_reference: string
          verification: string
        }
        ComputedFields: never
        Insert: {
          cap_price: number
          created_at?: string
          created_by: string
          effective_from: string
          effective_to?: string | null
          id?: string
          organization_id: string
          product_id: string
          region?: string | null
          source_reference: string
          verification?: string
        }
        Update: {
          cap_price?: number
          created_at?: string
          created_by?: string
          effective_from?: string
          effective_to?: string | null
          id?: string
          organization_id?: string
          product_id?: string
          region?: string | null
          source_reference?: string
          verification?: string
        }
        Relationships: [
          {
            foreignKeyName: "regulatory_price_schedules_organization_id_fkey"
            columns: ["organization_id"]
            isOneToOne: false
            referencedRelation: "organizations"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "regulatory_price_schedules_organization_id_product_id_fkey"
            columns: ["organization_id", "product_id"]
            isOneToOne: false
            referencedRelation: "fuel_products"
            referencedColumns: ["organization_id", "id"]
          },
        ]
      }
      role_permissions: {
        Row: {
          permission_key: string
          role_id: string
        }
        ComputedFields: never
        Insert: {
          permission_key: string
          role_id: string
        }
        Update: {
          permission_key?: string
          role_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "role_permissions_permission_key_fkey"
            columns: ["permission_key"]
            isOneToOne: false
            referencedRelation: "permissions"
            referencedColumns: ["key"]
          },
          {
            foreignKeyName: "role_permissions_role_id_fkey"
            columns: ["role_id"]
            isOneToOne: false
            referencedRelation: "roles"
            referencedColumns: ["id"]
          },
        ]
      }
      roles: {
        Row: {
          created_at: string
          description: string
          id: string
          is_system: boolean
          key: string
          name: string
          organization_id: string | null
          sort_order: number
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          description?: string
          id?: string
          is_system?: boolean
          key: string
          name: string
          organization_id?: string | null
          sort_order?: number
        }
        Update: {
          created_at?: string
          description?: string
          id?: string
          is_system?: boolean
          key?: string
          name?: string
          organization_id?: string | null
          sort_order?: number
        }
        Relationships: [
          {
            foreignKeyName: "roles_organization_id_fkey"
            columns: ["organization_id"]
            isOneToOne: false
            referencedRelation: "organizations"
            referencedColumns: ["id"]
          },
        ]
      }
      shift_assignments: {
        Row: {
          duty: string
          id: string
          member_id: string | null
          nozzle_id: string | null
          organization_id: string
          person_name: string
          shift_id: string
          station_id: string
        }
        ComputedFields: never
        Insert: {
          duty?: string
          id?: string
          member_id?: string | null
          nozzle_id?: string | null
          organization_id: string
          person_name: string
          shift_id: string
          station_id: string
        }
        Update: {
          duty?: string
          id?: string
          member_id?: string | null
          nozzle_id?: string | null
          organization_id?: string
          person_name?: string
          shift_id?: string
          station_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "shift_assignments_organization_id_member_id_fkey"
            columns: ["organization_id", "member_id"]
            isOneToOne: false
            referencedRelation: "organization_members"
            referencedColumns: ["organization_id", "id"]
          },
          {
            foreignKeyName: "shift_assignments_station_id_shift_id_fkey"
            columns: ["station_id", "shift_id"]
            isOneToOne: false
            referencedRelation: "shifts"
            referencedColumns: ["station_id", "id"]
          },
        ]
      }
      shift_money_records: {
        Row: {
          amount: number
          authorized_by_name: string | null
          category: string
          counterparty: string | null
          decided_at: string | null
          decided_by: string | null
          decision: string | null
          decision_reason: string | null
          id: string
          idempotency_key: string
          legal_entity_id: string
          litres: number | null
          note: string | null
          organization_id: string
          product_id: string | null
          recorded_at: string
          recorded_by: string | null
          reference: string | null
          shift_id: string
          station_id: string
          verification: string
          void_reason: string | null
          voided_at: string | null
          voided_by: string | null
        }
        ComputedFields: never
        Insert: {
          amount: number
          authorized_by_name?: string | null
          category: string
          counterparty?: string | null
          decided_at?: string | null
          decided_by?: string | null
          decision?: string | null
          decision_reason?: string | null
          id?: string
          idempotency_key: string
          legal_entity_id: string
          litres?: number | null
          note?: string | null
          organization_id: string
          product_id?: string | null
          recorded_at?: string
          recorded_by?: string | null
          reference?: string | null
          shift_id: string
          station_id: string
          verification?: string
          void_reason?: string | null
          voided_at?: string | null
          voided_by?: string | null
        }
        Update: {
          amount?: number
          authorized_by_name?: string | null
          category?: string
          counterparty?: string | null
          decided_at?: string | null
          decided_by?: string | null
          decision?: string | null
          decision_reason?: string | null
          id?: string
          idempotency_key?: string
          legal_entity_id?: string
          litres?: number | null
          note?: string | null
          organization_id?: string
          product_id?: string | null
          recorded_at?: string
          recorded_by?: string | null
          reference?: string | null
          shift_id?: string
          station_id?: string
          verification?: string
          void_reason?: string | null
          voided_at?: string | null
          voided_by?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "shift_money_records_organization_id_legal_entity_id_statio_fkey"
            columns: ["organization_id", "legal_entity_id", "station_id"]
            isOneToOne: false
            referencedRelation: "stations"
            referencedColumns: ["organization_id", "legal_entity_id", "id"]
          },
          {
            foreignKeyName: "shift_money_records_organization_id_product_id_fkey"
            columns: ["organization_id", "product_id"]
            isOneToOne: false
            referencedRelation: "fuel_products"
            referencedColumns: ["organization_id", "id"]
          },
          {
            foreignKeyName: "shift_money_records_station_id_shift_id_fkey"
            columns: ["station_id", "shift_id"]
            isOneToOne: false
            referencedRelation: "shifts"
            referencedColumns: ["station_id", "id"]
          },
        ]
      }
      shift_nozzle_tanks: {
        Row: {
          allocation_pct: number
          assignment_id: string | null
          basis: string
          created_at: string
          nozzle_id: string
          organization_id: string
          product_id: string
          shift_id: string
          station_id: string
          tank_id: string
        }
        ComputedFields: never
        Insert: {
          allocation_pct: number
          assignment_id?: string | null
          basis?: string
          created_at?: string
          nozzle_id: string
          organization_id: string
          product_id: string
          shift_id: string
          station_id: string
          tank_id: string
        }
        Update: {
          allocation_pct?: number
          assignment_id?: string | null
          basis?: string
          created_at?: string
          nozzle_id?: string
          organization_id?: string
          product_id?: string
          shift_id?: string
          station_id?: string
          tank_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "shift_nozzle_tanks_assignment_id_fkey"
            columns: ["assignment_id"]
            isOneToOne: false
            referencedRelation: "nozzle_tank_assignments"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shift_nozzle_tanks_shift_id_nozzle_id_fkey"
            columns: ["shift_id", "nozzle_id"]
            isOneToOne: false
            referencedRelation: "shift_nozzles"
            referencedColumns: ["shift_id", "nozzle_id"]
          },
          {
            foreignKeyName: "shift_nozzle_tanks_station_id_product_id_nozzle_id_fkey"
            columns: ["station_id", "product_id", "nozzle_id"]
            isOneToOne: false
            referencedRelation: "nozzles"
            referencedColumns: ["station_id", "product_id", "id"]
          },
          {
            foreignKeyName: "shift_nozzle_tanks_station_id_product_id_tank_id_fkey"
            columns: ["station_id", "product_id", "tank_id"]
            isOneToOne: false
            referencedRelation: "tanks"
            referencedColumns: ["station_id", "product_id", "id"]
          },
        ]
      }
      shift_nozzles: {
        Row: {
          is_active: boolean
          nozzle_id: string
          organization_id: string
          shift_id: string
          station_id: string
        }
        ComputedFields: never
        Insert: {
          is_active?: boolean
          nozzle_id: string
          organization_id: string
          shift_id: string
          station_id: string
        }
        Update: {
          is_active?: boolean
          nozzle_id?: string
          organization_id?: string
          shift_id?: string
          station_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "shift_nozzles_station_id_nozzle_id_fkey"
            columns: ["station_id", "nozzle_id"]
            isOneToOne: false
            referencedRelation: "nozzles"
            referencedColumns: ["station_id", "id"]
          },
          {
            foreignKeyName: "shift_nozzles_station_id_shift_id_fkey"
            columns: ["station_id", "shift_id"]
            isOneToOne: false
            referencedRelation: "shifts"
            referencedColumns: ["station_id", "id"]
          },
        ]
      }
      shift_status_history: {
        Row: {
          actor_id: string | null
          created_at: string
          from_status: string | null
          id: string
          organization_id: string
          reason: string | null
          report_version: number
          shift_id: string
          station_id: string
          to_status: string
        }
        ComputedFields: never
        Insert: {
          actor_id?: string | null
          created_at?: string
          from_status?: string | null
          id?: string
          organization_id: string
          reason?: string | null
          report_version: number
          shift_id: string
          station_id: string
          to_status: string
        }
        Update: {
          actor_id?: string | null
          created_at?: string
          from_status?: string | null
          id?: string
          organization_id?: string
          reason?: string | null
          report_version?: number
          shift_id?: string
          station_id?: string
          to_status?: string
        }
        Relationships: [
          {
            foreignKeyName: "shift_status_history_station_id_shift_id_fkey"
            columns: ["station_id", "shift_id"]
            isOneToOne: false
            referencedRelation: "shifts"
            referencedColumns: ["station_id", "id"]
          },
        ]
      }
      shift_templates: {
        Row: {
          created_at: string
          end_time: string
          id: string
          is_active: boolean
          legal_entity_id: string
          name: string
          organization_id: string
          start_time: string
          station_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          end_time: string
          id?: string
          is_active?: boolean
          legal_entity_id: string
          name: string
          organization_id: string
          start_time: string
          station_id: string
        }
        Update: {
          created_at?: string
          end_time?: string
          id?: string
          is_active?: boolean
          legal_entity_id?: string
          name?: string
          organization_id?: string
          start_time?: string
          station_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "shift_templates_organization_id_legal_entity_id_station_id_fkey"
            columns: ["organization_id", "legal_entity_id", "station_id"]
            isOneToOne: false
            referencedRelation: "stations"
            referencedColumns: ["organization_id", "legal_entity_id", "id"]
          },
        ]
      }
      shifts: {
        Row: {
          approved_at: string | null
          business_date: string
          closed_at: string | null
          closing_started_at: string | null
          counted_cash: number | null
          fiscal_reference: string | null
          fiscal_total: number | null
          float_note: string | null
          id: string
          idempotency_key: string
          is_late: boolean
          legal_entity_id: string
          name: string
          needs_rereconciliation: boolean
          opened_at: string
          opened_by: string
          opening_float: number
          opening_notes: string | null
          organization_id: string
          report_version: number
          reviewed_at: string | null
          reviewed_by: string | null
          row_version: number
          station_id: string
          status: string
          submitted_at: string | null
          submitted_by: string | null
          template_id: string | null
          variance_explanation: string | null
          ops_mark_closing: undefined | null
        }
        ComputedFields: "ops_mark_closing"
        Insert: {
          approved_at?: string | null
          business_date: string
          closed_at?: string | null
          closing_started_at?: string | null
          counted_cash?: number | null
          fiscal_reference?: string | null
          fiscal_total?: number | null
          float_note?: string | null
          id?: string
          idempotency_key: string
          is_late?: boolean
          legal_entity_id: string
          name: string
          needs_rereconciliation?: boolean
          opened_at: string
          opened_by: string
          opening_float: number
          opening_notes?: string | null
          organization_id: string
          report_version?: number
          reviewed_at?: string | null
          reviewed_by?: string | null
          row_version?: number
          station_id: string
          status?: string
          submitted_at?: string | null
          submitted_by?: string | null
          template_id?: string | null
          variance_explanation?: string | null
        }
        Update: {
          approved_at?: string | null
          business_date?: string
          closed_at?: string | null
          closing_started_at?: string | null
          counted_cash?: number | null
          fiscal_reference?: string | null
          fiscal_total?: number | null
          float_note?: string | null
          id?: string
          idempotency_key?: string
          is_late?: boolean
          legal_entity_id?: string
          name?: string
          needs_rereconciliation?: boolean
          opened_at?: string
          opened_by?: string
          opening_float?: number
          opening_notes?: string | null
          organization_id?: string
          report_version?: number
          reviewed_at?: string | null
          reviewed_by?: string | null
          row_version?: number
          station_id?: string
          status?: string
          submitted_at?: string | null
          submitted_by?: string | null
          template_id?: string | null
          variance_explanation?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "shifts_organization_id_legal_entity_id_station_id_fkey"
            columns: ["organization_id", "legal_entity_id", "station_id"]
            isOneToOne: false
            referencedRelation: "stations"
            referencedColumns: ["organization_id", "legal_entity_id", "id"]
          },
          {
            foreignKeyName: "shifts_template_id_fkey"
            columns: ["template_id"]
            isOneToOne: false
            referencedRelation: "shift_templates"
            referencedColumns: ["id"]
          },
        ]
      }
      station_assignments: {
        Row: {
          created_at: string
          id: string
          member_id: string
          organization_id: string
          station_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          id?: string
          member_id: string
          organization_id: string
          station_id: string
        }
        Update: {
          created_at?: string
          id?: string
          member_id?: string
          organization_id?: string
          station_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "station_assignments_organization_id_fkey"
            columns: ["organization_id"]
            isOneToOne: false
            referencedRelation: "organizations"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "station_assignments_organization_id_member_id_fkey"
            columns: ["organization_id", "member_id"]
            isOneToOne: false
            referencedRelation: "organization_members"
            referencedColumns: ["organization_id", "id"]
          },
          {
            foreignKeyName: "station_assignments_organization_id_station_id_fkey"
            columns: ["organization_id", "station_id"]
            isOneToOne: false
            referencedRelation: "stations"
            referencedColumns: ["organization_id", "id"]
          },
        ]
      }
      station_settings: {
        Row: {
          business_day_start: string
          case_response_hours: number
          cash_variance_abs: number
          critical_multiplier: number
          delivery_variance_abs_litres: number
          fuel_variance_abs_litres: number
          fuel_variance_pct: number
          is_24_hours: boolean
          late_report_hours: number
          legal_entity_id: string
          negative_stock_policy: string
          organization_id: string
          row_version: number
          sales_gap_abs: number
          standard_float: number
          station_id: string
          updated_at: string
          updated_by: string | null
        }
        ComputedFields: never
        Insert: {
          business_day_start?: string
          case_response_hours?: number
          cash_variance_abs?: number
          critical_multiplier?: number
          delivery_variance_abs_litres?: number
          fuel_variance_abs_litres?: number
          fuel_variance_pct?: number
          is_24_hours?: boolean
          late_report_hours?: number
          legal_entity_id: string
          negative_stock_policy?: string
          organization_id: string
          row_version?: number
          sales_gap_abs?: number
          standard_float?: number
          station_id: string
          updated_at?: string
          updated_by?: string | null
        }
        Update: {
          business_day_start?: string
          case_response_hours?: number
          cash_variance_abs?: number
          critical_multiplier?: number
          delivery_variance_abs_litres?: number
          fuel_variance_abs_litres?: number
          fuel_variance_pct?: number
          is_24_hours?: boolean
          late_report_hours?: number
          legal_entity_id?: string
          negative_stock_policy?: string
          organization_id?: string
          row_version?: number
          sales_gap_abs?: number
          standard_float?: number
          station_id?: string
          updated_at?: string
          updated_by?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "station_settings_organization_id_legal_entity_id_station_i_fkey"
            columns: ["organization_id", "legal_entity_id", "station_id"]
            isOneToOne: false
            referencedRelation: "stations"
            referencedColumns: ["organization_id", "legal_entity_id", "id"]
          },
        ]
      }
      stations: {
        Row: {
          address: string | null
          code: string
          created_at: string
          id: string
          latitude: number | null
          legal_entity_id: string
          longitude: number | null
          name: string
          operating_hours: string | null
          organization_id: string
          phone: string | null
          region: string | null
          status: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          address?: string | null
          code: string
          created_at?: string
          id?: string
          latitude?: number | null
          legal_entity_id: string
          longitude?: number | null
          name: string
          operating_hours?: string | null
          organization_id: string
          phone?: string | null
          region?: string | null
          status?: string
          updated_at?: string
        }
        Update: {
          address?: string | null
          code?: string
          created_at?: string
          id?: string
          latitude?: number | null
          legal_entity_id?: string
          longitude?: number | null
          name?: string
          operating_hours?: string | null
          organization_id?: string
          phone?: string | null
          region?: string | null
          status?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "stations_organization_id_fkey"
            columns: ["organization_id"]
            isOneToOne: false
            referencedRelation: "organizations"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "stations_organization_id_legal_entity_id_fkey"
            columns: ["organization_id", "legal_entity_id"]
            isOneToOne: false
            referencedRelation: "legal_entities"
            referencedColumns: ["organization_id", "id"]
          },
        ]
      }
      stock_adjustments: {
        Row: {
          adjustment_type: string
          decided_at: string | null
          decided_by: string | null
          decision_reason: string | null
          id: string
          idempotency_key: string
          legal_entity_id: string
          occurred_at: string
          organization_id: string
          quantity: number
          reason: string
          requested_at: string
          requested_by: string
          station_id: string
          status: string
          tank_id: string
        }
        ComputedFields: never
        Insert: {
          adjustment_type: string
          decided_at?: string | null
          decided_by?: string | null
          decision_reason?: string | null
          id?: string
          idempotency_key: string
          legal_entity_id: string
          occurred_at: string
          organization_id: string
          quantity: number
          reason: string
          requested_at?: string
          requested_by: string
          station_id: string
          status?: string
          tank_id: string
        }
        Update: {
          adjustment_type?: string
          decided_at?: string | null
          decided_by?: string | null
          decision_reason?: string | null
          id?: string
          idempotency_key?: string
          legal_entity_id?: string
          occurred_at?: string
          organization_id?: string
          quantity?: number
          reason?: string
          requested_at?: string
          requested_by?: string
          station_id?: string
          status?: string
          tank_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "stock_adjustments_organization_id_legal_entity_id_station__fkey"
            columns: ["organization_id", "legal_entity_id", "station_id"]
            isOneToOne: false
            referencedRelation: "stations"
            referencedColumns: ["organization_id", "legal_entity_id", "id"]
          },
          {
            foreignKeyName: "stock_adjustments_station_id_tank_id_fkey"
            columns: ["station_id", "tank_id"]
            isOneToOne: false
            referencedRelation: "tanks"
            referencedColumns: ["station_id", "id"]
          },
        ]
      }
      stock_movements: {
        Row: {
          balance_after: number
          business_date: string
          created_at: string
          created_by: string | null
          id: string
          legal_entity_id: string
          movement_type: string
          occurred_at: string
          organization_id: string
          product_id: string
          quantity: number
          reason: string | null
          reverses_movement_id: string | null
          source_id: string
          source_line: string
          source_type: string
          station_id: string
          tank_id: string
        }
        ComputedFields: never
        Insert: {
          balance_after: number
          business_date: string
          created_at?: string
          created_by?: string | null
          id?: string
          legal_entity_id: string
          movement_type: string
          occurred_at: string
          organization_id: string
          product_id: string
          quantity: number
          reason?: string | null
          reverses_movement_id?: string | null
          source_id: string
          source_line?: string
          source_type: string
          station_id: string
          tank_id: string
        }
        Update: {
          balance_after?: number
          business_date?: string
          created_at?: string
          created_by?: string | null
          id?: string
          legal_entity_id?: string
          movement_type?: string
          occurred_at?: string
          organization_id?: string
          product_id?: string
          quantity?: number
          reason?: string | null
          reverses_movement_id?: string | null
          source_id?: string
          source_line?: string
          source_type?: string
          station_id?: string
          tank_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "stock_movements_organization_id_legal_entity_id_station_id_fkey"
            columns: ["organization_id", "legal_entity_id", "station_id"]
            isOneToOne: false
            referencedRelation: "stations"
            referencedColumns: ["organization_id", "legal_entity_id", "id"]
          },
          {
            foreignKeyName: "stock_movements_reverses_movement_id_fkey"
            columns: ["reverses_movement_id"]
            isOneToOne: true
            referencedRelation: "stock_movements"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "stock_movements_station_id_product_id_tank_id_fkey"
            columns: ["station_id", "product_id", "tank_id"]
            isOneToOne: false
            referencedRelation: "tanks"
            referencedColumns: ["station_id", "product_id", "id"]
          },
        ]
      }
      stock_transfer_receipts: {
        Row: {
          id: string
          idempotency_key: string
          litres: number
          organization_id: string
          received_at: string
          received_by: string
          station_id: string
          transfer_id: string
        }
        ComputedFields: never
        Insert: {
          id?: string
          idempotency_key: string
          litres: number
          organization_id: string
          received_at: string
          received_by: string
          station_id: string
          transfer_id: string
        }
        Update: {
          id?: string
          idempotency_key?: string
          litres?: number
          organization_id?: string
          received_at?: string
          received_by?: string
          station_id?: string
          transfer_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "stock_transfer_receipts_transfer_id_fkey"
            columns: ["transfer_id"]
            isOneToOne: false
            referencedRelation: "stock_transfers"
            referencedColumns: ["id"]
          },
        ]
      }
      stock_transfers: {
        Row: {
          closed_at: string | null
          closed_by: string | null
          dispatched_at: string
          dispatched_by: string
          dispatched_litres: number
          id: string
          idempotency_key: string
          legal_entity_id: string
          organization_id: string
          product_id: string
          received_litres: number
          reference: string | null
          station_id: string
          status: string
          tank_id: string
          to_station_id: string
          to_tank_id: string
        }
        ComputedFields: never
        Insert: {
          closed_at?: string | null
          closed_by?: string | null
          dispatched_at: string
          dispatched_by: string
          dispatched_litres: number
          id?: string
          idempotency_key: string
          legal_entity_id: string
          organization_id: string
          product_id: string
          received_litres?: number
          reference?: string | null
          station_id: string
          status?: string
          tank_id: string
          to_station_id: string
          to_tank_id: string
        }
        Update: {
          closed_at?: string | null
          closed_by?: string | null
          dispatched_at?: string
          dispatched_by?: string
          dispatched_litres?: number
          id?: string
          idempotency_key?: string
          legal_entity_id?: string
          organization_id?: string
          product_id?: string
          received_litres?: number
          reference?: string | null
          station_id?: string
          status?: string
          tank_id?: string
          to_station_id?: string
          to_tank_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "stock_transfers_organization_id_legal_entity_id_station_id_fkey"
            columns: ["organization_id", "legal_entity_id", "station_id"]
            isOneToOne: false
            referencedRelation: "stations"
            referencedColumns: ["organization_id", "legal_entity_id", "id"]
          },
          {
            foreignKeyName: "stock_transfers_organization_id_legal_entity_id_to_station_fkey"
            columns: ["organization_id", "legal_entity_id", "to_station_id"]
            isOneToOne: false
            referencedRelation: "stations"
            referencedColumns: ["organization_id", "legal_entity_id", "id"]
          },
          {
            foreignKeyName: "stock_transfers_station_id_product_id_tank_id_fkey"
            columns: ["station_id", "product_id", "tank_id"]
            isOneToOne: false
            referencedRelation: "tanks"
            referencedColumns: ["station_id", "product_id", "id"]
          },
          {
            foreignKeyName: "stock_transfers_to_station_id_product_id_to_tank_id_fkey"
            columns: ["to_station_id", "product_id", "to_tank_id"]
            isOneToOne: false
            referencedRelation: "tanks"
            referencedColumns: ["station_id", "product_id", "id"]
          },
        ]
      }
      subscription_plans: {
        Row: {
          created_at: string
          currency_code: string
          description: string
          features: string[]
          id: string
          is_active: boolean
          key: string
          name: string
          price_is_minimum: boolean
          price_per_station_monthly: number | null
          sort_order: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          currency_code?: string
          description?: string
          features?: string[]
          id?: string
          is_active?: boolean
          key: string
          name: string
          price_is_minimum?: boolean
          price_per_station_monthly?: number | null
          sort_order?: number
          updated_at?: string
        }
        Update: {
          created_at?: string
          currency_code?: string
          description?: string
          features?: string[]
          id?: string
          is_active?: boolean
          key?: string
          name?: string
          price_is_minimum?: boolean
          price_per_station_monthly?: number | null
          sort_order?: number
          updated_at?: string
        }
        Relationships: []
      }
      subscriptions: {
        Row: {
          created_at: string
          current_period_end: string | null
          id: string
          organization_id: string
          plan_id: string
          status: string
          trial_ends_at: string | null
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          current_period_end?: string | null
          id?: string
          organization_id: string
          plan_id: string
          status?: string
          trial_ends_at?: string | null
          updated_at?: string
        }
        Update: {
          created_at?: string
          current_period_end?: string | null
          id?: string
          organization_id?: string
          plan_id?: string
          status?: string
          trial_ends_at?: string | null
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "subscriptions_organization_id_fkey"
            columns: ["organization_id"]
            isOneToOne: true
            referencedRelation: "organizations"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "subscriptions_plan_id_fkey"
            columns: ["plan_id"]
            isOneToOne: false
            referencedRelation: "subscription_plans"
            referencedColumns: ["id"]
          },
        ]
      }
      support_ticket_notes: {
        Row: {
          author_id: string
          body: string
          created_at: string
          id: string
          ticket_id: string
          visible_to_customer: boolean
        }
        ComputedFields: never
        Insert: {
          author_id: string
          body: string
          created_at?: string
          id?: string
          ticket_id: string
          visible_to_customer?: boolean
        }
        Update: {
          author_id?: string
          body?: string
          created_at?: string
          id?: string
          ticket_id?: string
          visible_to_customer?: boolean
        }
        Relationships: [
          {
            foreignKeyName: "support_ticket_notes_ticket_id_fkey"
            columns: ["ticket_id"]
            isOneToOne: false
            referencedRelation: "support_tickets"
            referencedColumns: ["id"]
          },
        ]
      }
      support_tickets: {
        Row: {
          assigned_to: string | null
          contact_email: string
          contact_name: string
          created_at: string
          description: string
          id: string
          organization_id: string | null
          priority: string
          raised_by: string | null
          resolved_at: string | null
          source: string
          status: string
          subject: string
          ticket_no: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          assigned_to?: string | null
          contact_email?: string
          contact_name?: string
          created_at?: string
          description: string
          id?: string
          organization_id?: string | null
          priority?: string
          raised_by?: string | null
          resolved_at?: string | null
          source: string
          status?: string
          subject: string
          ticket_no: string
          updated_at?: string
        }
        Update: {
          assigned_to?: string | null
          contact_email?: string
          contact_name?: string
          created_at?: string
          description?: string
          id?: string
          organization_id?: string | null
          priority?: string
          raised_by?: string | null
          resolved_at?: string | null
          source?: string
          status?: string
          subject?: string
          ticket_no?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "support_tickets_organization_id_fkey"
            columns: ["organization_id"]
            isOneToOne: false
            referencedRelation: "organizations"
            referencedColumns: ["id"]
          },
        ]
      }
      tank_book_balances: {
        Row: {
          last_movement_at: string | null
          movement_count: number
          organization_id: string
          quantity: number
          station_id: string
          tank_id: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          last_movement_at?: string | null
          movement_count?: number
          organization_id: string
          quantity?: number
          station_id: string
          tank_id: string
          updated_at?: string
        }
        Update: {
          last_movement_at?: string | null
          movement_count?: number
          organization_id?: string
          quantity?: number
          station_id?: string
          tank_id?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "tank_book_balances_tank_id_fkey"
            columns: ["tank_id"]
            isOneToOne: true
            referencedRelation: "tanks"
            referencedColumns: ["id"]
          },
        ]
      }
      tank_calibration_charts: {
        Row: {
          created_at: string
          created_by: string
          decided_at: string | null
          decided_by: string | null
          decision_reason: string | null
          height_unit: string
          id: string
          legal_entity_id: string
          notes: string | null
          organization_id: string
          source_reference: string
          station_id: string
          status: string
          tank_id: string
          version: number
          volume_unit: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          created_by: string
          decided_at?: string | null
          decided_by?: string | null
          decision_reason?: string | null
          height_unit?: string
          id?: string
          legal_entity_id: string
          notes?: string | null
          organization_id: string
          source_reference: string
          station_id: string
          status?: string
          tank_id: string
          version: number
          volume_unit?: string
        }
        Update: {
          created_at?: string
          created_by?: string
          decided_at?: string | null
          decided_by?: string | null
          decision_reason?: string | null
          height_unit?: string
          id?: string
          legal_entity_id?: string
          notes?: string | null
          organization_id?: string
          source_reference?: string
          station_id?: string
          status?: string
          tank_id?: string
          version?: number
          volume_unit?: string
        }
        Relationships: [
          {
            foreignKeyName: "tank_calibration_charts_organization_id_legal_entity_id_st_fkey"
            columns: ["organization_id", "legal_entity_id", "station_id"]
            isOneToOne: false
            referencedRelation: "stations"
            referencedColumns: ["organization_id", "legal_entity_id", "id"]
          },
          {
            foreignKeyName: "tank_calibration_charts_station_id_tank_id_fkey"
            columns: ["station_id", "tank_id"]
            isOneToOne: false
            referencedRelation: "tanks"
            referencedColumns: ["station_id", "id"]
          },
        ]
      }
      tank_calibration_points: {
        Row: {
          chart_id: string
          height_mm: number
          id: string
          organization_id: string
          station_id: string
          volume_litres: number
        }
        ComputedFields: never
        Insert: {
          chart_id: string
          height_mm: number
          id?: string
          organization_id: string
          station_id: string
          volume_litres: number
        }
        Update: {
          chart_id?: string
          height_mm?: number
          id?: string
          organization_id?: string
          station_id?: string
          volume_litres?: number
        }
        Relationships: [
          {
            foreignKeyName: "tank_calibration_points_chart_id_fkey"
            columns: ["chart_id"]
            isOneToOne: false
            referencedRelation: "tank_calibration_charts"
            referencedColumns: ["id"]
          },
        ]
      }
      tank_readings: {
        Row: {
          above_safe_capacity: boolean
          chart_id: string | null
          delivery_id: string | null
          dip_mm: number | null
          id: string
          kind: string
          legal_entity_id: string
          method: string
          organization_id: string
          provenance: string
          recorded_at: string
          recorded_by: string | null
          shift_id: string | null
          station_id: string
          taken_at: string
          tank_id: string
          temperature_c: number | null
          volume_litres: number
          water_mm: number | null
        }
        ComputedFields: never
        Insert: {
          above_safe_capacity?: boolean
          chart_id?: string | null
          delivery_id?: string | null
          dip_mm?: number | null
          id?: string
          kind: string
          legal_entity_id: string
          method: string
          organization_id: string
          provenance?: string
          recorded_at?: string
          recorded_by?: string | null
          shift_id?: string | null
          station_id: string
          taken_at: string
          tank_id: string
          temperature_c?: number | null
          volume_litres: number
          water_mm?: number | null
        }
        Update: {
          above_safe_capacity?: boolean
          chart_id?: string | null
          delivery_id?: string | null
          dip_mm?: number | null
          id?: string
          kind?: string
          legal_entity_id?: string
          method?: string
          organization_id?: string
          provenance?: string
          recorded_at?: string
          recorded_by?: string | null
          shift_id?: string | null
          station_id?: string
          taken_at?: string
          tank_id?: string
          temperature_c?: number | null
          volume_litres?: number
          water_mm?: number | null
        }
        Relationships: [
          {
            foreignKeyName: "tank_readings_chart_id_fkey"
            columns: ["chart_id"]
            isOneToOne: false
            referencedRelation: "tank_calibration_charts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "tank_readings_delivery_fkey"
            columns: ["delivery_id"]
            isOneToOne: false
            referencedRelation: "fuel_deliveries"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "tank_readings_organization_id_legal_entity_id_station_id_fkey"
            columns: ["organization_id", "legal_entity_id", "station_id"]
            isOneToOne: false
            referencedRelation: "stations"
            referencedColumns: ["organization_id", "legal_entity_id", "id"]
          },
          {
            foreignKeyName: "tank_readings_shift_fkey"
            columns: ["shift_id"]
            isOneToOne: false
            referencedRelation: "shifts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "tank_readings_station_id_tank_id_fkey"
            columns: ["station_id", "tank_id"]
            isOneToOne: false
            referencedRelation: "tanks"
            referencedColumns: ["station_id", "id"]
          },
        ]
      }
      tanks: {
        Row: {
          capacity_litres: number
          code: string
          created_at: string
          created_by: string | null
          id: string
          legal_entity_id: string
          measurement_method: string
          min_reserve_litres: number
          name: string
          organization_id: string
          product_id: string
          row_version: number
          safe_capacity_litres: number
          station_id: string
          status: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          capacity_litres: number
          code: string
          created_at?: string
          created_by?: string | null
          id?: string
          legal_entity_id: string
          measurement_method?: string
          min_reserve_litres?: number
          name?: string
          organization_id: string
          product_id: string
          row_version?: number
          safe_capacity_litres: number
          station_id: string
          status?: string
          updated_at?: string
        }
        Update: {
          capacity_litres?: number
          code?: string
          created_at?: string
          created_by?: string | null
          id?: string
          legal_entity_id?: string
          measurement_method?: string
          min_reserve_litres?: number
          name?: string
          organization_id?: string
          product_id?: string
          row_version?: number
          safe_capacity_litres?: number
          station_id?: string
          status?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "tanks_organization_id_legal_entity_id_station_id_fkey"
            columns: ["organization_id", "legal_entity_id", "station_id"]
            isOneToOne: false
            referencedRelation: "stations"
            referencedColumns: ["organization_id", "legal_entity_id", "id"]
          },
          {
            foreignKeyName: "tanks_organization_id_product_id_fkey"
            columns: ["organization_id", "product_id"]
            isOneToOne: false
            referencedRelation: "fuel_products"
            referencedColumns: ["organization_id", "id"]
          },
        ]
      }
      tax_codes: {
        Row: {
          applies_to: string
          code: string
          created_at: string
          id: string
          is_active: boolean
          legal_entity_id: string
          name: string
          organization_id: string
          rate_pct: number
          updated_at: string
          updated_by: string | null
        }
        ComputedFields: never
        Insert: {
          applies_to: string
          code: string
          created_at?: string
          id?: string
          is_active?: boolean
          legal_entity_id: string
          name: string
          organization_id: string
          rate_pct: number
          updated_at?: string
          updated_by?: string | null
        }
        Update: {
          applies_to?: string
          code?: string
          created_at?: string
          id?: string
          is_active?: boolean
          legal_entity_id?: string
          name?: string
          organization_id?: string
          rate_pct?: number
          updated_at?: string
          updated_by?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "tax_codes_organization_id_legal_entity_id_fkey"
            columns: ["organization_id", "legal_entity_id"]
            isOneToOne: false
            referencedRelation: "legal_entities"
            referencedColumns: ["organization_id", "id"]
          },
        ]
      }
    }
    Views: {
      ledger_lines_view: {
        Row: {
          account_code: string | null
          account_id: string | null
          account_name: string | null
          account_type: string | null
          credit: number | null
          debit: number | null
          description: string | null
          entry_date: string | null
          entry_number: number | null
          id: string | null
          journal_entry_id: string | null
          legal_entity_id: string | null
          line_no: number | null
          memo: string | null
          organization_id: string | null
          posted_at: string | null
          product_id: string | null
          product_name: string | null
          quantity: number | null
          reversed_by_entry_id: string | null
          reverses_entry_id: string | null
          source_type: string | null
          station_id: string | null
          station_name: string | null
          subtype: string | null
        }
        ComputedFields: never
        Relationships: [
          {
            foreignKeyName: "journal_entries_reversed_by_entry_id_fkey"
            columns: ["reversed_by_entry_id"]
            isOneToOne: false
            referencedRelation: "journal_entries"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "journal_entries_reverses_entry_id_fkey"
            columns: ["reverses_entry_id"]
            isOneToOne: false
            referencedRelation: "journal_entries"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "journal_lines_entity_station_fkey"
            columns: ["legal_entity_id", "station_id"]
            isOneToOne: false
            referencedRelation: "stations"
            referencedColumns: ["legal_entity_id", "id"]
          },
          {
            foreignKeyName: "journal_lines_legal_entity_id_account_id_fkey"
            columns: ["legal_entity_id", "account_id"]
            isOneToOne: false
            referencedRelation: "chart_of_accounts"
            referencedColumns: ["legal_entity_id", "id"]
          },
          {
            foreignKeyName: "journal_lines_legal_entity_id_journal_entry_id_fkey"
            columns: ["legal_entity_id", "journal_entry_id"]
            isOneToOne: false
            referencedRelation: "journal_entries"
            referencedColumns: ["legal_entity_id", "id"]
          },
          {
            foreignKeyName: "journal_lines_org_entity_fkey"
            columns: ["organization_id", "legal_entity_id"]
            isOneToOne: false
            referencedRelation: "legal_entities"
            referencedColumns: ["organization_id", "id"]
          },
          {
            foreignKeyName: "journal_lines_organization_id_fkey"
            columns: ["organization_id"]
            isOneToOne: false
            referencedRelation: "organizations"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "journal_lines_organization_id_product_id_fkey"
            columns: ["organization_id", "product_id"]
            isOneToOne: false
            referencedRelation: "fuel_products"
            referencedColumns: ["organization_id", "id"]
          },
          {
            foreignKeyName: "journal_lines_organization_id_station_id_fkey"
            columns: ["organization_id", "station_id"]
            isOneToOne: false
            referencedRelation: "stations"
            referencedColumns: ["organization_id", "id"]
          },
        ]
      }
    }
    Functions: {
      accept_invitation: { Args: { _token: string }; Returns: string }
      accessible_entity_ids: {
        Args: Record<PropertyKey, never>
        Returns: string[]
      }
      accessible_station_ids: {
        Args: Record<PropertyKey, never>
        Returns: string[]
      }
      account_statement: {
        Args: {
          _code: string
          _entity?: string
          _from: string
          _limit?: number
          _offset?: number
          _org: string
          _station?: string
          _to: string
        }
        Returns: Json
      }
      accounting_entity: {
        Args: { _entity: string; _perm: string }
        Returns: {
          created_at: string
          currency_code: string
          id: string
          name: string
          organization_id: string
          registration_number: string | null
          status: string
          tax_identification_number: string | null
          updated_at: string
        }
        SetofOptions: {
          from: "*"
          to: "legal_entities"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      accounting_settings_ensure: {
        Args: { _entity: string }
        Returns: undefined
      }
      accounting_setup: {
        Args: { _entity: string; _org: string }
        Returns: Json
      }
      allocate_party_credit: {
        Args: { _amount: number; _credit: string; _invoice: string }
        Returns: undefined
      }
      approve_shift_reopen: {
        Args: { _reason: string; _shift: string }
        Returns: undefined
      }
      assert_scope: {
        Args: { _entity: string; _org: string; _station: string }
        Returns: undefined
      }
      assign_member_role: {
        Args: {
          _entity?: string
          _member: string
          _role: string
          _station?: string
        }
        Returns: string
      }
      balance_sheet: {
        Args: { _as_of: string; _entity?: string; _org: string }
        Returns: Json
      }
      bank_reconciliation: {
        Args: { _account: string; _as_of?: string; _org: string }
        Returns: Json
      }
      case_assign: {
        Args: { _assignee: string; _case: string; _due?: string }
        Returns: undefined
      }
      case_close: {
        Args: { _case: string; _reason: string; _resolution: string }
        Returns: undefined
      }
      case_comment: {
        Args: { _case: string; _note: string }
        Returns: undefined
      }
      case_reopen: {
        Args: { _case: string; _reason: string }
        Returns: undefined
      }
      case_view_perms: { Args: { _type: string }; Returns: string[] }
      cash_flow_statement: {
        Args: { _entity?: string; _from: string; _org: string; _to: string }
        Returns: Json
      }
      cash_overview: { Args: { _entity: string; _org: string }; Returns: Json }
      cash_side_label: {
        Args: {
          _account: string
          _entity: string
          _role: string
          _station: string
        }
        Returns: string
      }
      cash_transfer_list: {
        Args: {
          _entity: string
          _limit?: number
          _org: string
          _status?: string
        }
        Returns: Json
      }
      chart_list: { Args: { _entity: string; _org: string }; Returns: Json }
      chart_volume: {
        Args: { _chart: string; _height_mm: number }
        Returns: number
      }
      closing_checklist: {
        Args: { _org: string; _period: string }
        Returns: Json
      }
      comparison_period: {
        Args: { _from: string; _to: string }
        Returns: Record<string, unknown>
      }
      confirm_account_mappings: {
        Args: { _entity: string }
        Returns: undefined
      }
      consolidated_statements: {
        Args: { _from: string; _org: string; _to: string }
        Returns: Json
      }
      cost_apply: {
        Args: {
          _date: string
          _event: string
          _journal: string
          _kind: string
          _product: string
          _qty: number
          _reverses?: string
          _station: string
          _value: number
        }
        Returns: undefined
      }
      cost_quote: {
        Args: { _product: string; _qty: number; _station: string }
        Returns: number
      }
      create_invitation: {
        Args: {
          _email: string
          _entity?: string
          _org: string
          _role: string
          _station?: string
        }
        Returns: string
      }
      create_organization: {
        Args: { _legal_entity_name?: string; _name: string }
        Returns: string
      }
      daily_report_approve: {
        Args: { _date: string; _station: string }
        Returns: undefined
      }
      daily_report_list: {
        Args: { _date?: string; _limit?: number; _station: string }
        Returns: Json
      }
      daily_report_refresh: {
        Args: { _date: string; _station: string }
        Returns: string
      }
      dashboard_overview: {
        Args: {
          _entity?: string
          _from: string
          _org: string
          _station?: string
          _to: string
        }
        Returns: Json
      }
      dec2: { Args: { _v: number }; Returns: string }
      decide_calibration_chart: {
        Args: { _approve: boolean; _chart: string; _reason?: string }
        Returns: undefined
      }
      decide_cash_transfer: {
        Args: { _approve: boolean; _id: string; _reason?: string }
        Returns: string
      }
      decide_delivery: {
        Args: { _approve: boolean; _delivery: string; _reason?: string }
        Returns: undefined
      }
      decide_difference_writeoff: {
        Args: { _approve: boolean; _id: string; _reason?: string }
        Returns: string
      }
      decide_expense: {
        Args: { _approve: boolean; _id: string; _reason?: string }
        Returns: string
      }
      decide_meter_event: {
        Args: { _approve: boolean; _event: string; _reason?: string }
        Returns: undefined
      }
      decide_shift_money: {
        Args: { _approve: boolean; _reason?: string; _record: string }
        Returns: undefined
      }
      decide_stock_adjustment: {
        Args: { _adjustment: string; _approve: boolean; _reason?: string }
        Returns: undefined
      }
      decide_supplier_payment: {
        Args: { _approve: boolean; _doc: string; _reason?: string }
        Returns: string
      }
      demo_litres: {
        Args: { _base: number; _d: string; _idx: number; _prod: number }
        Returns: number
      }
      dispatch_transfer: {
        Args: {
          _dispatched_at: string
          _from_tank: string
          _idempotency_key: string
          _litres: number
          _reference: string
          _to_tank: string
        }
        Returns: string
      }
      ensure_periods: {
        Args: { _entity: string; _from: string; _to: string }
        Returns: undefined
      }
      evidence_station: { Args: { _name: string }; Returns: string }
      expense_duplicates: {
        Args: {
          _amount: number
          _date: string
          _entity: string
          _payee: string
          _reference: string
          _self: string
        }
        Returns: Json
      }
      expense_from_template: {
        Args: { _month: string; _template: string }
        Returns: string
      }
      expense_list: {
        Args: {
          _entity?: string
          _from?: string
          _limit?: number
          _offset?: number
          _org: string
          _station?: string
          _status?: string
          _to?: string
        }
        Returns: Json
      }
      expense_setup: { Args: { _entity: string; _org: string }; Returns: Json }
      expense_summary: {
        Args: {
          _entity?: string
          _from: string
          _org: string
          _station?: string
          _to: string
        }
        Returns: Json
      }
      fin_account: {
        Args: { _entity: string; _id: string }
        Returns: {
          account_id: string
          account_number: string | null
          bank_name: string | null
          created_at: string
          created_by: string | null
          id: string
          is_active: boolean
          kind: string
          legal_entity_id: string
          name: string
          organization_id: string
          station_id: string | null
          updated_at: string
          updated_by: string | null
        }
        SetofOptions: {
          from: "*"
          to: "financial_accounts"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      fin_allocate: {
        Args: {
          _allocations: Json
          _credit: Omit<
            Database["public"]["Tables"]["party_documents"]["Row"],
            Database["public"]["Tables"]["party_documents"]["ComputedFields"]
          >
        }
        Returns: undefined
      }
      fin_amount: { Args: { _v: number; _what?: string }; Returns: number }
      fin_approve: {
        Args: {
          _amount: number
          _creator: string
          _entity: string
          _id: string
          _org: string
          _subject: string
        }
        Returns: boolean
      }
      fin_balance: { Args: { _account: string }; Returns: number }
      fin_check_funds: {
        Args: {
          _out: number
          f: Omit<
            Database["public"]["Tables"]["financial_accounts"]["Row"],
            Database["public"]["Tables"]["financial_accounts"]["ComputedFields"]
          >
        }
        Returns: undefined
      }
      fin_difference_balance: {
        Args: { _entity: string; _station: string }
        Returns: number
      }
      fin_line: {
        Args: {
          _account: string
          _credit: number
          _debit: number
          _memo: string
          _station: string
        }
        Returns: Json
      }
      fin_money_accounts: { Args: { _entities: string[] }; Returns: string[] }
      fin_post_cash_transfer: { Args: { _id: string }; Returns: string }
      fin_post_expense: { Args: { _id: string }; Returns: string }
      fin_post_party_document: { Args: { _doc: string }; Returns: string }
      fin_ready: { Args: { _entity: string }; Returns: undefined }
      fin_required_approvals: {
        Args: { _amount: number; _entity: string; _subject: string }
        Returns: number
      }
      fin_reverse: {
        Args: { _journal: string; _org: string; _reason: string }
        Returns: string
      }
      fin_setup: { Args: { _entity: string; _org: string }; Returns: Json }
      fin_tax: {
        Args: {
          _amount: number
          _entity: string
          _side: string
          _tax_code: string
        }
        Returns: number
      }
      fin_today: { Args: { _org: string }; Returns: string }
      fin_view_entity: {
        Args: { _entity: string; _org: string; _perm: string }
        Returns: undefined
      }
      finance_lines: {
        Args: {
          _entity_ids: string[]
          _org: string
          _org_wide: boolean
          _station_ids: string[]
        }
        Returns: {
          account_code: string
          account_name: string
          account_type: string
          credit: number
          debit: number
          entry_date: string
          journal_entry_id: string
          pl_section: string
          posted_at: string
          product_id: string
          quantity: number
          station_id: string
          subtype: string
        }[]
      }
      finance_perf_lines: {
        Args: {
          _entity_ids: string[]
          _org: string
          _org_wide: boolean
          _station_ids: string[]
        }
        Returns: {
          account_code: string
          account_name: string
          account_type: string
          credit: number
          debit: number
          entry_date: string
          journal_entry_id: string
          pl_section: string
          posted_at: string
          product_id: string
          quantity: number
          station_id: string
          subtype: string
        }[]
      }
      finance_scope: {
        Args: {
          _entity?: string
          _org: string
          _perm: string
          _station?: string
        }
        Returns: Record<string, unknown>
      }
      fuel_overview: {
        Args: { _entity?: string; _org: string; _station?: string }
        Returns: Json
      }
      get_invitation: {
        Args: { _token: string }
        Returns: {
          email: string
          organization_name: string
          role_name: string
          status: string
        }[]
      }
      has_permission: {
        Args: {
          _entity?: string
          _org: string
          _perm: string
          _station?: string
        }
        Returns: boolean
      }
      import_bank_statement: {
        Args: { _account: string; _file_name: string; _lines: Json }
        Returns: Json
      }
      inventory_cost_history: {
        Args: {
          _limit?: number
          _org: string
          _product: string
          _station: string
        }
        Returns: Json
      }
      inventory_valuation: {
        Args: { _entity?: string; _org: string; _station?: string }
        Returns: Json
      }
      is_platform_admin: { Args: Record<PropertyKey, never>; Returns: boolean }
      join_demo: { Args: Record<PropertyKey, never>; Returns: string }
      journal_detail: {
        Args: { _journal: string; _org: string }
        Returns: Json
      }
      journal_list: {
        Args: {
          _entity?: string
          _from?: string
          _limit?: number
          _offset?: number
          _org: string
          _source?: string
          _station?: string
          _to?: string
        }
        Returns: Json
      }
      ledger_lines: {
        Args: {
          _entity?: string
          _from?: string
          _limit?: number
          _offset?: number
          _org: string
          _sections?: string[]
          _station?: string
          _subtypes?: string[]
          _to?: string
          _types?: string[]
        }
        Returns: {
          account_code: string
          account_name: string
          account_type: string
          credit: string
          currency_code: string
          debit: string
          description: string
          entry_date: string
          entry_number: number
          id: string
          is_reversal: boolean
          is_reversed: boolean
          journal_entry_id: string
          legal_entity_name: string
          memo: string
          pl_section: string
          product_name: string
          quantity: string
          station_name: string
        }[]
      }
      ledger_totals: {
        Args: {
          _entity?: string
          _from?: string
          _org: string
          _sections?: string[]
          _station?: string
          _subtypes?: string[]
          _to?: string
          _types?: string[]
        }
        Returns: {
          currency_code: string
          line_count: number
          net_debit: string
          total_credit: string
          total_debit: string
        }[]
      }
      lock_period: { Args: { _period: string }; Returns: undefined }
      match_bank_line: {
        Args: { _journal_lines: string[]; _line: string }
        Returns: undefined
      }
      money_category_perm: { Args: { _category: string }; Returns: string }
      my_access: { Args: { _org: string }; Returns: Json }
      my_support_tickets: { Args: { _org: string }; Returns: Json }
      nozzle_current_reading: {
        Args: { _nozzle: string }
        Returns: Record<string, unknown>
      }
      open_shift: {
        Args: {
          _business_date: string
          _float: number
          _float_note: string
          _idempotency_key: string
          _name: string
          _notes: string
          _nozzles: Json
          _opened_at?: string
          _staff: Json
          _station: string
          _tanks: Json
          _template: string
        }
        Returns: string
      }
      ops_actor: { Args: Record<PropertyKey, never>; Returns: string }
      ops_business_date: {
        Args: { _at: string; _station: string }
        Returns: string
      }
      ops_can: {
        Args: { _perms: string[]; _station: string }
        Returns: boolean
      }
      ops_case_sync: {
        Args: {
          _amount: number
          _key: string
          _litres: number
          _run: string
          _run_version: number
          _s: Omit<
            Database["public"]["Tables"]["stations"]["Row"],
            Database["public"]["Tables"]["stations"]["ComputedFields"]
          >
          _severity: string
          _sh: Omit<
            Database["public"]["Tables"]["shifts"]["Row"],
            Database["public"]["Tables"]["shifts"]["ComputedFields"]
          >
          _state: string
          _summary: string
          _title: string
          _type: string
          _verification: string
        }
        Returns: string
      }
      ops_cases_stale: {
        Args: { _note: string; _shift: string }
        Returns: undefined
      }
      ops_dashboard: {
        Args: {
          _entity?: string
          _from: string
          _org: string
          _station?: string
          _to: string
        }
        Returns: Json
      }
      ops_gap_totals: { Args: { _tanks: Json }; Returns: Json }
      ops_has_evidence: {
        Args: { _id: string; _type: string }
        Returns: boolean
      }
      ops_history: {
        Args: {
          _reason?: string
          _sh: Omit<
            Database["public"]["Tables"]["shifts"]["Row"],
            Database["public"]["Tables"]["shifts"]["ComputedFields"]
          >
          _to: string
        }
        Returns: undefined
      }
      ops_lock_station: { Args: { _station: string }; Returns: undefined }
      ops_mark_closing: {
        Args: {
          _sh: Omit<
            Database["public"]["Tables"]["shifts"]["Row"],
            Database["public"]["Tables"]["shifts"]["ComputedFields"]
          >
        }
        Returns: undefined
      }
      ops_move: {
        Args: {
          _at: string
          _line: string
          _qty: number
          _reason?: string
          _reverses?: string
          _source_id: string
          _source_type: string
          _tank: string
          _type: string
        }
        Returns: string
      }
      ops_open_case: {
        Args: {
          _amount?: number
          _litres?: number
          _s: Omit<
            Database["public"]["Tables"]["stations"]["Row"],
            Database["public"]["Tables"]["stations"]["ComputedFields"]
          >
          _severity: string
          _source_id: string
          _source_key: string
          _source_type: string
          _summary: string
          _title: string
          _type: string
        }
        Returns: string
      }
      ops_outbox: {
        Args: {
          _date: string
          _event_type: string
          _payload: Json
          _s: Omit<
            Database["public"]["Tables"]["stations"]["Row"],
            Database["public"]["Tables"]["stations"]["ComputedFields"]
          >
          _source_id: string
          _source_ref: string
          _source_type: string
        }
        Returns: undefined
      }
      ops_redact_calc: {
        Args: { _calc: Json; _cash: boolean; _sales: boolean }
        Returns: Json
      }
      ops_reopen: {
        Args: {
          _reason: string
          _sh: Omit<
            Database["public"]["Tables"]["shifts"]["Row"],
            Database["public"]["Tables"]["shifts"]["ComputedFields"]
          >
        }
        Returns: undefined
      }
      ops_require: {
        Args: { _message: string; _perms: string[]; _station: string }
        Returns: undefined
      }
      ops_reverse_source: {
        Args: {
          _line_prefix: string
          _reason: string
          _source_id: string
          _source_type: string
        }
        Returns: number
      }
      ops_scope: {
        Args: {
          _entity: string
          _org: string
          _perms: string[]
          _station: string
        }
        Returns: string[]
      }
      ops_station: {
        Args: { _perms: string[]; _station: string }
        Returns: {
          address: string | null
          code: string
          created_at: string
          id: string
          latitude: number | null
          legal_entity_id: string
          longitude: number | null
          name: string
          operating_hours: string | null
          organization_id: string
          phone: string | null
          region: string | null
          status: string
          updated_at: string
        }
        SetofOptions: {
          from: "*"
          to: "stations"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      ops_status: {
        Args: { _multiplier: number; _tolerance: number; _variance: number }
        Returns: string
      }
      ops_tank_gaps: {
        Args: { _from: string; _stations: string[]; _to: string }
        Returns: Json
      }
      ops_tank_observations: {
        Args: { _tanks: string[]; _until: string }
        Returns: {
          book: number
          business_date: string
          gap: number
          kind: string
          physical: number
          reading_id: string
          shift_id: string
          station_id: string
          taken_at: string
          tank_id: string
          validity: string
          verification: string
        }[]
      }
      ops_tank_reading: {
        Args: {
          _delivery?: string
          _kind: string
          _reading: Json
          _shift?: string
          _tank: string
        }
        Returns: {
          above_safe_capacity: boolean
          chart_id: string | null
          delivery_id: string | null
          dip_mm: number | null
          id: string
          kind: string
          legal_entity_id: string
          method: string
          organization_id: string
          provenance: string
          recorded_at: string
          recorded_by: string | null
          shift_id: string | null
          station_id: string
          taken_at: string
          tank_id: string
          temperature_c: number | null
          volume_litres: number
          water_mm: number | null
        }
        SetofOptions: {
          from: "*"
          to: "tank_readings"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      ops_write_run: {
        Args: {
          _calc: Json
          _sh: Omit<
            Database["public"]["Tables"]["shifts"]["Row"],
            Database["public"]["Tables"]["shifts"]["ComputedFields"]
          >
        }
        Returns: string
      }
      party_aging: {
        Args: { _as_of?: string; _entity: string; _org: string; _side: string }
        Returns: Json
      }
      party_list: {
        Args: { _entity: string; _kind: string; _org: string }
        Returns: Json
      }
      party_module: { Args: { _kind: string }; Returns: string }
      party_open: { Args: { _as_of?: string; _doc: string }; Returns: number }
      party_statement: { Args: { _org: string; _party: string }; Returns: Json }
      pct_change: { Args: { _cur: number; _prev: number }; Returns: string }
      pending_approvals: {
        Args: { _entity: string; _org: string }
        Returns: Json
      }
      period_list: { Args: { _entity: string; _org: string }; Returns: Json }
      perm_any_station_ids: { Args: { _perms: string[] }; Returns: string[] }
      perm_entity_ids: { Args: { _perm: string }; Returns: string[] }
      perm_org_ids: { Args: { _perm: string }; Returns: string[] }
      perm_station_ids: { Args: { _perm: string }; Returns: string[] }
      platform_add_station: {
        Args: {
          _code: string
          _entity: string
          _name: string
          _org: string
          _region: string
        }
        Returns: string
      }
      platform_add_ticket_note: {
        Args: { _body: string; _ticket: string; _visible: boolean }
        Returns: string
      }
      platform_admin_list: { Args: Record<PropertyKey, never>; Returns: Json }
      platform_create_organization: {
        Args: {
          _legal_entity_name: string
          _name: string
          _owner_email: string
          _plan_key: string
          _station_limit: number
          _trial_days: number
        }
        Returns: Json
      }
      platform_create_ticket: {
        Args: {
          _contact_email: string
          _contact_name: string
          _description: string
          _org: string
          _priority: string
          _subject: string
        }
        Returns: string
      }
      platform_grant_admin: { Args: { _email: string }; Returns: undefined }
      platform_guard: { Args: Record<PropertyKey, never>; Returns: undefined }
      platform_health: { Args: Record<PropertyKey, never>; Returns: Json }
      platform_invite_owner: {
        Args: { _email: string; _org: string }
        Returns: string
      }
      platform_invoices_list: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      platform_issue_invoice: {
        Args: {
          _due_date: string
          _note?: string
          _org: string
          _period_end: string
          _period_start: string
          _station_count: number
          _unit_price: number
        }
        Returns: string
      }
      platform_new_invitation: {
        Args: { _mail: string; _org: string }
        Returns: string
      }
      platform_org: {
        Args: { _org: string }
        Returns: {
          country_code: string
          created_at: string
          created_by: string | null
          currency_code: string
          default_locale: string
          id: string
          is_demo: boolean
          name: string
          station_limit: number | null
          status: string
          suspended_at: string | null
          suspended_reason: string | null
          timezone: string
          updated_at: string
        }
        SetofOptions: {
          from: "*"
          to: "organizations"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      platform_org_detail: { Args: { _org: string }; Returns: Json }
      platform_org_list: { Args: Record<PropertyKey, never>; Returns: Json }
      platform_organizations: {
        Args: Record<PropertyKey, never>
        Returns: {
          created_at: string
          id: string
          is_demo: boolean
          member_count: number
          name: string
          plan_name: string
          station_count: number
          status: string
          subscription_id: string
          subscription_status: string
          trial_ends_at: string
        }[]
      }
      platform_overview: { Args: Record<PropertyKey, never>; Returns: Json }
      platform_price_caps_list: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      platform_record_payment: {
        Args: {
          _amount: number
          _invoice: string
          _method: string
          _paid_on: string
          _reference: string
        }
        Returns: string
      }
      platform_revoke_admin: {
        Args: { _email: string; _reason: string }
        Returns: undefined
      }
      platform_revoke_invitation: { Args: { _id: string }; Returns: undefined }
      platform_save_price_cap: {
        Args: {
          _from: string
          _price: number
          _product: string
          _region: string
          _source: string
        }
        Returns: string
      }
      platform_set_org_status: {
        Args: { _org: string; _reason: string; _status: string }
        Returns: undefined
      }
      platform_set_subscription: {
        Args: {
          _org: string
          _period_end: string
          _plan_key: string
          _station_limit: number
          _status: string
          _trial_ends: string
        }
        Returns: undefined
      }
      platform_set_user_suspended: {
        Args: { _reason: string; _suspended: boolean; _user: string }
        Returns: undefined
      }
      platform_tickets: { Args: Record<PropertyKey, never>; Returns: Json }
      platform_today: { Args: Record<PropertyKey, never>; Returns: string }
      platform_trends: { Args: Record<PropertyKey, never>; Returns: Json }
      platform_update_ticket: {
        Args: {
          _assign_to_me: boolean
          _priority: string
          _status: string
          _ticket: string
        }
        Returns: undefined
      }
      platform_usage: { Args: Record<PropertyKey, never>; Returns: Json }
      platform_users: { Args: { _search: string }; Returns: Json }
      platform_void_invoice: {
        Args: { _invoice: string; _reason: string }
        Returns: undefined
      }
      platform_withdraw_price_cap: {
        Args: { _id: string; _reason: string }
        Returns: undefined
      }
      post_cash_transfer: { Args: { _id: string }; Returns: string }
      post_expense: { Args: { _id: string }; Returns: string }
      post_journal: {
        Args: {
          _actor: string
          _date: string
          _description: string
          _entity: string
          _lines: Json
          _reason?: string
          _reverses?: string
          _source_id: string
          _source_type: string
        }
        Returns: string
      }
      post_manual_journal: {
        Args: {
          _date: string
          _description: string
          _entity: string
          _idempotency_key: string
          _lines: Json
          _reason: string
        }
        Returns: string
      }
      post_operational_event: {
        Args: { _event: string; _input?: Json }
        Returns: Json
      }
      post_year_end_close: {
        Args: { _entity: string; _year: number }
        Returns: string
      }
      posting_account: {
        Args: { _entity: string; _product?: string; _role: string }
        Returns: string
      }
      posting_block: {
        Args: {
          e: Omit<
            Database["public"]["Tables"]["pending_posting_events"]["Row"],
            Database["public"]["Tables"]["pending_posting_events"]["ComputedFields"]
          >
          st: Omit<
            Database["public"]["Tables"]["accounting_settings"]["Row"],
            Database["public"]["Tables"]["accounting_settings"]["ComputedFields"]
          >
        }
        Returns: Json
      }
      posting_line: {
        Args: {
          _credit: number
          _debit: number
          _entity: string
          _memo: string
          _product: string
          _qty: number
          _role: string
          _station: string
        }
        Returns: Json
      }
      posting_queue: {
        Args: {
          _entity?: string
          _limit?: number
          _offset?: number
          _org: string
          _station?: string
          _status?: string
        }
        Returns: Json
      }
      posting_roles: {
        Args: Record<PropertyKey, never>
        Returns: {
          default_code: string
          label: string
          per_product: boolean
          role: string
          sort: number
        }[]
      }
      profit_and_loss: {
        Args: {
          _entity?: string
          _from: string
          _org: string
          _station?: string
          _to: string
        }
        Returns: Json
      }
      raise_support_ticket: {
        Args: { _description: string; _org: string; _subject: string }
        Returns: string
      }
      ratio_text: {
        Args: { _den: number; _factor: number; _num: number; _scale: number }
        Returns: string
      }
      receive_transfer: {
        Args: {
          _final: boolean
          _idempotency_key: string
          _litres: number
          _received_at: string
          _transfer: string
        }
        Returns: string
      }
      record_delivery: {
        Args: { _d: Json; _idempotency_key: string; _tank: string }
        Returns: string
      }
      record_incident: {
        Args: {
          _description: string
          _idempotency_key: string
          _kind: string
          _occurred_at: string
          _severity: string
          _shift: string
          _station: string
        }
        Returns: string
      }
      record_meter_event: {
        Args: {
          _idempotency_key: string
          _new: number
          _nozzle: string
          _occurred_at: string
          _previous: number
          _provenance?: string
          _reason: string
          _reference?: string
          _type: string
        }
        Returns: string
      }
      record_non_sale: {
        Args: {
          _authorized_by_name: string
          _idempotency_key: string
          _kind: string
          _litres: number
          _nozzle: string
          _occurred_at: string
          _reason: string
          _returned_to_tank: string
          _shift: string
        }
        Returns: string
      }
      record_party_document: {
        Args: {
          _account: string
          _allocations?: Json
          _amount: number
          _date: string
          _description: string
          _doc_type: string
          _due: string
          _key: string
          _number: string
          _party: string
          _station: string
          _tax_code: string
        }
        Returns: string
      }
      record_party_payment: {
        Args: {
          _allocations?: Json
          _amount: number
          _date: string
          _financial_account: string
          _key: string
          _party: string
          _reference: string
        }
        Returns: string
      }
      record_pump_reading: {
        Args: {
          _fuel_price_id?: string
          _kind: string
          _nozzle: string
          _reading: number
          _shift: string
          _taken_at?: string
        }
        Returns: string
      }
      record_shift_money: {
        Args: {
          _amount: number
          _category: string
          _details: Json
          _idempotency_key: string
          _shift: string
        }
        Returns: string
      }
      record_shift_tank_reading: {
        Args: { _reading: Json; _shift: string; _tank: string }
        Returns: string
      }
      record_spot_tank_reading: {
        Args: { _reading: Json; _tank: string }
        Returns: string
      }
      register_evidence: {
        Args: {
          _file_name: string
          _mime_type: string
          _note?: string
          _size_bytes: number
          _station: string
          _storage_path: string
          _subject_id: string
          _subject_type: string
        }
        Returns: string
      }
      remove_member_role: { Args: { _id: string }; Returns: undefined }
      request_cash_transfer: {
        Args: {
          _amount: number
          _charges: number
          _date: string
          _entity: string
          _from_account: string
          _from_role: string
          _key: string
          _note: string
          _reference: string
          _station: string
          _to_account: string
          _to_role: string
        }
        Returns: string
      }
      request_difference_writeoff: {
        Args: {
          _amount: number
          _case: string
          _date: string
          _kind: string
          _reason: string
          _station: string
        }
        Returns: string
      }
      request_shift_reopen: {
        Args: { _reason: string; _shift: string }
        Returns: undefined
      }
      request_stock_adjustment: {
        Args: {
          _idempotency_key: string
          _occurred_at: string
          _quantity: number
          _reason: string
          _tank: string
          _type: string
        }
        Returns: string
      }
      reverse_cash_transfer: {
        Args: { _id: string; _reason: string }
        Returns: string
      }
      reverse_difference_writeoff: {
        Args: { _id: string; _reason: string }
        Returns: string
      }
      reverse_expense: {
        Args: { _id: string; _reason: string }
        Returns: string
      }
      reverse_journal: {
        Args: { _date?: string; _entry: string; _reason: string }
        Returns: string
      }
      reverse_operational_posting: {
        Args: { _event: string; _reason: string }
        Returns: Json
      }
      reverse_party_document: {
        Args: { _doc: string; _reason: string }
        Returns: string
      }
      revoke_invitation: { Args: { _id: string }; Returns: undefined }
      role_grantable: {
        Args: { _org: string; _role: string }
        Returns: boolean
      }
      save_account: {
        Args: {
          _active: boolean
          _code: string
          _entity: string
          _id: string
          _name: string
          _pl_section: string
          _subtype: string
          _type: string
        }
        Returns: string
      }
      save_accounting_settings: {
        Args: {
          _entity: string
          _posting_from: string
          _tax_policy: string
          _tax_rate: number
        }
        Returns: undefined
      }
      save_approval_rule: {
        Args: { _entity: string; _second_from: number; _subject: string }
        Returns: undefined
      }
      save_calibration_chart: {
        Args: {
          _notes?: string
          _points: Json
          _source_reference: string
          _tank: string
        }
        Returns: string
      }
      save_expense: {
        Args: {
          _amount: number
          _category: string
          _date: string
          _description: string
          _entity: string
          _financial_account: string
          _id: string
          _paid_from: string
          _party: string
          _payee: string
          _reference: string
          _station: string
          _tax_code: string
        }
        Returns: Json
      }
      save_expense_category: {
        Args: {
          _account: string
          _active: boolean
          _entity: string
          _id: string
          _name: string
        }
        Returns: string
      }
      save_expense_template: {
        Args: {
          _active: boolean
          _amount: number
          _category: string
          _day: number
          _entity: string
          _id: string
          _name: string
          _payee: string
          _station: string
        }
        Returns: string
      }
      save_financial_account: {
        Args: {
          _account_number: string
          _active: boolean
          _bank_name: string
          _entity: string
          _id: string
          _kind: string
          _name: string
          _station: string
        }
        Returns: string
      }
      save_fuel_product: {
        Args: {
          _code: string
          _id: string
          _is_active?: boolean
          _name: string
          _org: string
        }
        Returns: string
      }
      save_nozzle: {
        Args: {
          _code: string
          _id: string
          _meter_decimals?: number
          _meter_identifier?: string
          _product: string
          _pump: string
          _rollover_modulus?: number
          _station: string
          _status?: string
        }
        Returns: string
      }
      save_party: {
        Args: {
          _active: boolean
          _email: string
          _entity: string
          _id: string
          _kind: string
          _name: string
          _phone: string
          _terms: number
          _tin: string
        }
        Returns: string
      }
      save_pump: {
        Args: {
          _code: string
          _id: string
          _make_model?: string
          _name: string
          _serial?: string
          _station: string
          _status?: string
        }
        Returns: string
      }
      save_regulatory_price: {
        Args: {
          _cap: number
          _from: string
          _org: string
          _product: string
          _region: string
          _source_reference: string
          _to: string
        }
        Returns: string
      }
      save_shift_template: {
        Args: {
          _end: string
          _id: string
          _is_active?: boolean
          _name: string
          _start: string
          _station: string
        }
        Returns: string
      }
      save_station_settings: {
        Args: { _settings: Json; _station: string }
        Returns: undefined
      }
      save_tank: {
        Args: {
          _capacity: number
          _code: string
          _id: string
          _method?: string
          _min_reserve: number
          _name: string
          _product: string
          _safe_capacity: number
          _station: string
          _status?: string
        }
        Returns: string
      }
      save_tax_code: {
        Args: {
          _active: boolean
          _applies: string
          _code: string
          _entity: string
          _id: string
          _name: string
          _rate: number
        }
        Returns: string
      }
      scope_currency: {
        Args: { _entities: string[]; _org: string }
        Returns: string
      }
      seed_chart_additions: { Args: { _entity: string }; Returns: undefined }
      seed_chart_phase3: { Args: { _entity: string }; Returns: undefined }
      seed_chart_phase3b: { Args: { _entity: string }; Returns: undefined }
      seed_default_chart: { Args: { _entity: string }; Returns: undefined }
      seed_demo_operations: {
        Args: Record<PropertyKey, never>
        Returns: undefined
      }
      seed_demo_organization: {
        Args: Record<PropertyKey, never>
        Returns: undefined
      }
      set_account_mapping: {
        Args: {
          _account: string
          _entity: string
          _product: string
          _role: string
        }
        Returns: undefined
      }
      set_fuel_price: {
        Args: {
          _effective_from: string
          _price: number
          _product: string
          _reason: string
          _source_reference?: string
          _station: string
        }
        Returns: string
      }
      set_member_status: {
        Args: { _member: string; _status: string }
        Returns: undefined
      }
      set_nozzle_tanks: {
        Args: { _allocations: Json; _effective_from?: string; _nozzle: string }
        Returns: undefined
      }
      set_period_status: {
        Args: { _period: string; _status: string }
        Returns: undefined
      }
      set_shift_closing: {
        Args: {
          _counted_cash: number
          _fiscal_reference: string
          _fiscal_total: number
          _shift: string
          _variance_explanation: string
        }
        Returns: undefined
      }
      shift_begin_review: { Args: { _shift: string }; Returns: undefined }
      shift_calc: { Args: { _shift: string }; Returns: Json }
      shift_editable: {
        Args: { _perms: string[]; _shift: string }
        Returns: {
          approved_at: string | null
          business_date: string
          closed_at: string | null
          closing_started_at: string | null
          counted_cash: number | null
          fiscal_reference: string | null
          fiscal_total: number | null
          float_note: string | null
          id: string
          idempotency_key: string
          is_late: boolean
          legal_entity_id: string
          name: string
          needs_rereconciliation: boolean
          opened_at: string
          opened_by: string
          opening_float: number
          opening_notes: string | null
          organization_id: string
          report_version: number
          reviewed_at: string | null
          reviewed_by: string | null
          row_version: number
          station_id: string
          status: string
          submitted_at: string | null
          submitted_by: string | null
          template_id: string | null
          variance_explanation: string | null
        }
        SetofOptions: {
          from: "*"
          to: "shifts"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      shift_list: {
        Args: {
          _entity?: string
          _from?: string
          _limit?: number
          _org: string
          _station?: string
          _statuses?: string[]
          _to?: string
        }
        Returns: Json
      }
      shift_preview: { Args: { _shift: string }; Returns: Json }
      shift_rereconcile: { Args: { _shift: string }; Returns: string }
      shift_review: {
        Args: { _decision: string; _reason?: string; _shift: string }
        Returns: undefined
      }
      shift_submit: { Args: { _shift: string }; Returns: string }
      shift_view: { Args: { _shift: string }; Returns: Json }
      station_business_day: { Args: { _station: string }; Returns: Json }
      submit_expense: {
        Args: { _duplicate_note?: string; _id: string }
        Returns: undefined
      }
      sync_profile: {
        Args: {
          _email: string
          _full_name: string
          _id: string
          _verified: boolean
        }
        Returns: undefined
      }
      tank_dip_volume: {
        Args: { _height_mm: number; _tank: string }
        Returns: string
      }
      tank_gap_analysis: {
        Args: {
          _entity?: string
          _from: string
          _org: string
          _station?: string
          _to: string
        }
        Returns: Json
      }
      tank_variance_analysis: {
        Args: {
          _as_of: string
          _entity?: string
          _org: string
          _station?: string
        }
        Returns: Json
      }
      tax_report: {
        Args: { _entity: string; _from: string; _org: string; _to: string }
        Returns: Json
      }
      trial_balance: {
        Args: {
          _entity?: string
          _from: string
          _org: string
          _station?: string
          _to: string
        }
        Returns: Json
      }
      unmatch_bank_line: { Args: { _line: string }; Returns: undefined }
      user_can: {
        Args: { _perms: string[]; _station: string; _user: string }
        Returns: boolean
      }
      user_org_ids: { Args: Record<PropertyKey, never>; Returns: string[] }
      void_shift_record: {
        Args: { _id: string; _kind: string; _reason: string }
        Returns: undefined
      }
      writeoff_list: { Args: { _entity: string; _org: string }; Returns: Json }
      year_end_status: {
        Args: { _entity: string; _org: string }
        Returns: Json
      }
    }
    Enums: {
      [_ in never]: never
    }
    CompositeTypes: {
      [_ in never]: never
    }
  }
}

type DatabaseWithoutInternals = Omit<Database, "__InternalSupabase">

type DefaultSchema = DatabaseWithoutInternals[Extract<keyof Database, "public">]

export type Tables<
  DefaultSchemaTableNameOrOptions extends
    | keyof (DefaultSchema["Tables"] & DefaultSchema["Views"])
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
        DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
      DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])[TableName] extends {
      Row: infer R
    }
    ? R
    : never
  : DefaultSchemaTableNameOrOptions extends keyof (DefaultSchema["Tables"] &
        DefaultSchema["Views"])
    ? (DefaultSchema["Tables"] &
        DefaultSchema["Views"])[DefaultSchemaTableNameOrOptions] extends {
        Row: infer R
      }
      ? R
      : never
    : never

export type TablesInsert<
  DefaultSchemaTableNameOrOptions extends
    | keyof DefaultSchema["Tables"]
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"][TableName] extends {
      Insert: infer I
    }
    ? I
    : never
  : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema["Tables"]
    ? DefaultSchema["Tables"][DefaultSchemaTableNameOrOptions] extends {
        Insert: infer I
      }
      ? I
      : never
    : never

export type TablesUpdate<
  DefaultSchemaTableNameOrOptions extends
    | keyof DefaultSchema["Tables"]
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"][TableName] extends {
      Update: infer U
    }
    ? U
    : never
  : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema["Tables"]
    ? DefaultSchema["Tables"][DefaultSchemaTableNameOrOptions] extends {
        Update: infer U
      }
      ? U
      : never
    : never

export type Enums<
  DefaultSchemaEnumNameOrOptions extends
    | keyof DefaultSchema["Enums"]
    | { schema: keyof DatabaseWithoutInternals },
  EnumName extends (DefaultSchemaEnumNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"]
    : never) = never,
> = DefaultSchemaEnumNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"][EnumName]
  : DefaultSchemaEnumNameOrOptions extends keyof DefaultSchema["Enums"]
    ? DefaultSchema["Enums"][DefaultSchemaEnumNameOrOptions]
    : never

export type CompositeTypes<
  PublicCompositeTypeNameOrOptions extends
    | keyof DefaultSchema["CompositeTypes"]
    | { schema: keyof DatabaseWithoutInternals },
  CompositeTypeName extends (PublicCompositeTypeNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"]
    : never) = never,
> = PublicCompositeTypeNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"][CompositeTypeName]
  : PublicCompositeTypeNameOrOptions extends keyof DefaultSchema["CompositeTypes"]
    ? DefaultSchema["CompositeTypes"][PublicCompositeTypeNameOrOptions]
    : never

export const Constants = {
  public: {
    Enums: {},
  },
} as const
