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
      fuel_products: {
        Row: {
          code: string
          created_at: string
          id: string
          is_active: boolean
          name: string
          organization_id: string
          unit: string
        }
        ComputedFields: never
        Insert: {
          code: string
          created_at?: string
          id?: string
          is_active?: boolean
          name: string
          organization_id: string
          unit?: string
        }
        Update: {
          code?: string
          created_at?: string
          id?: string
          is_active?: boolean
          name?: string
          organization_id?: string
          unit?: string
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
          status: string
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
          status?: string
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
          status?: string
          timezone?: string
          updated_at?: string
        }
        Relationships: []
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
      comparison_period: {
        Args: { _from: string; _to: string }
        Returns: Record<string, unknown>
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
      demo_litres: {
        Args: { _base: number; _d: string; _idx: number; _prod: number }
        Returns: number
      }
      ensure_periods: {
        Args: { _entity: string; _from: string; _to: string }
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
      finance_scope: {
        Args: {
          _entity?: string
          _org: string
          _perm: string
          _station?: string
        }
        Returns: Record<string, unknown>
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
      is_platform_admin: { Args: Record<PropertyKey, never>; Returns: boolean }
      join_demo: { Args: Record<PropertyKey, never>; Returns: string }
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
      my_access: { Args: { _org: string }; Returns: Json }
      pct_change: { Args: { _cur: number; _prev: number }; Returns: string }
      perm_entity_ids: { Args: { _perm: string }; Returns: string[] }
      perm_org_ids: { Args: { _perm: string }; Returns: string[] }
      perm_station_ids: { Args: { _perm: string }; Returns: string[] }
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
      ratio_text: {
        Args: { _den: number; _factor: number; _num: number; _scale: number }
        Returns: string
      }
      remove_member_role: { Args: { _id: string }; Returns: undefined }
      reverse_journal: {
        Args: { _date?: string; _entry: string; _reason: string }
        Returns: string
      }
      revoke_invitation: { Args: { _id: string }; Returns: undefined }
      role_grantable: {
        Args: { _org: string; _role: string }
        Returns: boolean
      }
      scope_currency: {
        Args: { _entities: string[]; _org: string }
        Returns: string
      }
      seed_chart_additions: { Args: { _entity: string }; Returns: undefined }
      seed_default_chart: { Args: { _entity: string }; Returns: undefined }
      seed_demo_organization: {
        Args: Record<PropertyKey, never>
        Returns: undefined
      }
      set_member_status: {
        Args: { _member: string; _status: string }
        Returns: undefined
      }
      set_period_status: {
        Args: { _period: string; _status: string }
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
      user_org_ids: { Args: Record<PropertyKey, never>; Returns: string[] }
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
