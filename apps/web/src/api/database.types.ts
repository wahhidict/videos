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
      addresses: {
        Row: {
          created_at: string
          id: string
          is_default: boolean
          label: string
          location: unknown
          street_details: string
          user_id: string
          zone_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          id?: string
          is_default?: boolean
          label: string
          location: unknown
          street_details: string
          user_id: string
          zone_id: string
        }
        Update: {
          created_at?: string
          id?: string
          is_default?: boolean
          label?: string
          location?: unknown
          street_details?: string
          user_id?: string
          zone_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "addresses_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "addresses_zone_id_fkey"
            columns: ["zone_id"]
            isOneToOne: false
            referencedRelation: "service_zones"
            referencedColumns: ["id"]
          },
        ]
      }
      audit_logs: {
        Row: {
          action_type: string
          actor_user_id: string
          created_at: string
          entity_id: string
          entity_type: string
          id: string
          new_value: string | null
          previous_value: string | null
          reason: string
          request_reference: string
        }
        ComputedFields: never
        Insert: {
          action_type: string
          actor_user_id: string
          created_at?: string
          entity_id: string
          entity_type: string
          id?: string
          new_value?: string | null
          previous_value?: string | null
          reason: string
          request_reference: string
        }
        Update: {
          action_type?: string
          actor_user_id?: string
          created_at?: string
          entity_id?: string
          entity_type?: string
          id?: string
          new_value?: string | null
          previous_value?: string | null
          reason?: string
          request_reference?: string
        }
        Relationships: [
          {
            foreignKeyName: "audit_logs_actor_user_id_fkey"
            columns: ["actor_user_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      categories: {
        Row: {
          id: string
          name_ar: string
          restaurant_id: string
          sort_order: number
        }
        ComputedFields: never
        Insert: {
          id?: string
          name_ar: string
          restaurant_id: string
          sort_order?: number
        }
        Update: {
          id?: string
          name_ar?: string
          restaurant_id?: string
          sort_order?: number
        }
        Relationships: [
          {
            foreignKeyName: "categories_restaurant_id_fkey"
            columns: ["restaurant_id"]
            isOneToOne: false
            referencedRelation: "restaurants"
            referencedColumns: ["id"]
          },
        ]
      }
      commission_history: {
        Row: {
          changed_at: string
          changed_by_user_id: string
          id: string
          new_rate_percent: number | null
          previous_rate_percent: number | null
          reason: string
        }
        ComputedFields: never
        Insert: {
          changed_at?: string
          changed_by_user_id: string
          id?: string
          new_rate_percent?: number | null
          previous_rate_percent?: number | null
          reason: string
        }
        Update: {
          changed_at?: string
          changed_by_user_id?: string
          id?: string
          new_rate_percent?: number | null
          previous_rate_percent?: number | null
          reason?: string
        }
        Relationships: [
          {
            foreignKeyName: "commission_history_changed_by_user_id_fkey"
            columns: ["changed_by_user_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      commission_settings: {
        Row: {
          commission_rate_percent: number | null
          id: number
          updated_at: string
          updated_by_user_id: string | null
        }
        ComputedFields: never
        Insert: {
          commission_rate_percent?: number | null
          id?: number
          updated_at?: string
          updated_by_user_id?: string | null
        }
        Update: {
          commission_rate_percent?: number | null
          id?: number
          updated_at?: string
          updated_by_user_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "commission_settings_updated_by_user_id_fkey"
            columns: ["updated_by_user_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      complaints: {
        Row: {
          assigned_admin_id: string | null
          category: string
          created_at: string
          customer_id: string
          description: string
          id: string
          order_id: string | null
          priority: string
          resolution_note: string | null
          status: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          assigned_admin_id?: string | null
          category: string
          created_at?: string
          customer_id: string
          description: string
          id?: string
          order_id?: string | null
          priority: string
          resolution_note?: string | null
          status: string
          updated_at?: string
        }
        Update: {
          assigned_admin_id?: string | null
          category?: string
          created_at?: string
          customer_id?: string
          description?: string
          id?: string
          order_id?: string | null
          priority?: string
          resolution_note?: string | null
          status?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "complaints_assigned_admin_id_fkey"
            columns: ["assigned_admin_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "complaints_customer_id_fkey"
            columns: ["customer_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "complaints_order_id_fkey"
            columns: ["order_id"]
            isOneToOne: false
            referencedRelation: "orders"
            referencedColumns: ["id"]
          },
        ]
      }
      customer_profiles: {
        Row: {
          default_zone_id: string | null
          notes: string | null
          user_id: string
        }
        ComputedFields: never
        Insert: {
          default_zone_id?: string | null
          notes?: string | null
          user_id: string
        }
        Update: {
          default_zone_id?: string | null
          notes?: string | null
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "customer_profiles_default_zone_id_fkey"
            columns: ["default_zone_id"]
            isOneToOne: false
            referencedRelation: "service_zones"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "customer_profiles_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: true
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      deliveries: {
        Row: {
          accepted_at: string | null
          assigned_at: string
          delivered_at: string | null
          driver_id: string
          id: string
          offer_expires_at: string
          order_id: string
          picked_up_at: string | null
        }
        ComputedFields: never
        Insert: {
          accepted_at?: string | null
          assigned_at?: string
          delivered_at?: string | null
          driver_id: string
          id?: string
          offer_expires_at: string
          order_id: string
          picked_up_at?: string | null
        }
        Update: {
          accepted_at?: string | null
          assigned_at?: string
          delivered_at?: string | null
          driver_id?: string
          id?: string
          offer_expires_at?: string
          order_id?: string
          picked_up_at?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "deliveries_driver_id_fkey"
            columns: ["driver_id"]
            isOneToOne: false
            referencedRelation: "driver_profiles"
            referencedColumns: ["user_id"]
          },
          {
            foreignKeyName: "deliveries_order_id_fkey"
            columns: ["order_id"]
            isOneToOne: true
            referencedRelation: "orders"
            referencedColumns: ["id"]
          },
        ]
      }
      driver_locations: {
        Row: {
          driver_id: string
          id: number
          location: unknown
          recorded_at: string
        }
        ComputedFields: never
        Insert: {
          driver_id: string
          id?: number
          location: unknown
          recorded_at?: string
        }
        Update: {
          driver_id?: string
          id?: number
          location?: unknown
          recorded_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "driver_locations_driver_id_fkey"
            columns: ["driver_id"]
            isOneToOne: false
            referencedRelation: "driver_profiles"
            referencedColumns: ["user_id"]
          },
        ]
      }
      driver_profiles: {
        Row: {
          is_available_for_dispatch: boolean
          is_online: boolean
          national_id_hash: string | null
          rating_avg: number
          user_id: string
          zone_id: string | null
        }
        ComputedFields: never
        Insert: {
          is_available_for_dispatch?: boolean
          is_online?: boolean
          national_id_hash?: string | null
          rating_avg?: number
          user_id: string
          zone_id?: string | null
        }
        Update: {
          is_available_for_dispatch?: boolean
          is_online?: boolean
          national_id_hash?: string | null
          rating_avg?: number
          user_id?: string
          zone_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "driver_profiles_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: true
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "driver_profiles_zone_id_fkey"
            columns: ["zone_id"]
            isOneToOne: false
            referencedRelation: "service_zones"
            referencedColumns: ["id"]
          },
        ]
      }
      driver_receivables: {
        Row: {
          amount_d: number
          created_at: string
          driver_id: string
          id: string
          order_id: string
          restaurant_id: string
          settled_at: string | null
          settlement_id: string | null
          status: string
        }
        ComputedFields: never
        Insert: {
          amount_d: number
          created_at?: string
          driver_id: string
          id?: string
          order_id: string
          restaurant_id: string
          settled_at?: string | null
          settlement_id?: string | null
          status: string
        }
        Update: {
          amount_d?: number
          created_at?: string
          driver_id?: string
          id?: string
          order_id?: string
          restaurant_id?: string
          settled_at?: string | null
          settlement_id?: string | null
          status?: string
        }
        Relationships: [
          {
            foreignKeyName: "driver_receivables_driver_id_fkey"
            columns: ["driver_id"]
            isOneToOne: false
            referencedRelation: "driver_profiles"
            referencedColumns: ["user_id"]
          },
          {
            foreignKeyName: "driver_receivables_order_id_fkey"
            columns: ["order_id"]
            isOneToOne: true
            referencedRelation: "orders"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "driver_receivables_restaurant_id_fkey"
            columns: ["restaurant_id"]
            isOneToOne: false
            referencedRelation: "restaurants"
            referencedColumns: ["id"]
          },
        ]
      }
      driver_wallets: {
        Row: {
          driver_id: string
          prepaid_balance_p: number
          total_cash_collected: number
          total_commissions_deducted: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          driver_id: string
          prepaid_balance_p?: number
          total_cash_collected?: number
          total_commissions_deducted?: number
          updated_at?: string
        }
        Update: {
          driver_id?: string
          prepaid_balance_p?: number
          total_cash_collected?: number
          total_commissions_deducted?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "driver_wallets_driver_id_fkey"
            columns: ["driver_id"]
            isOneToOne: true
            referencedRelation: "driver_profiles"
            referencedColumns: ["user_id"]
          },
        ]
      }
      favorites: {
        Row: {
          created_at: string
          restaurant_id: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          restaurant_id: string
          user_id: string
        }
        Update: {
          created_at?: string
          restaurant_id?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "favorites_restaurant_id_fkey"
            columns: ["restaurant_id"]
            isOneToOne: false
            referencedRelation: "restaurants"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "favorites_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      financial_ledger: {
        Row: {
          actor_user_id: string
          amount: number
          balance_after: number | null
          balance_before: number | null
          created_at: string
          driver_id: string | null
          entry_type: string
          id: string
          order_id: string | null
          reason: string
          restaurant_id: string | null
          reversal_of_ledger_id: string | null
          status: string
        }
        ComputedFields: never
        Insert: {
          actor_user_id: string
          amount: number
          balance_after?: number | null
          balance_before?: number | null
          created_at?: string
          driver_id?: string | null
          entry_type: string
          id?: string
          order_id?: string | null
          reason: string
          restaurant_id?: string | null
          reversal_of_ledger_id?: string | null
          status?: string
        }
        Update: {
          actor_user_id?: string
          amount?: number
          balance_after?: number | null
          balance_before?: number | null
          created_at?: string
          driver_id?: string | null
          entry_type?: string
          id?: string
          order_id?: string | null
          reason?: string
          restaurant_id?: string | null
          reversal_of_ledger_id?: string | null
          status?: string
        }
        Relationships: [
          {
            foreignKeyName: "financial_ledger_actor_user_id_fkey"
            columns: ["actor_user_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "financial_ledger_driver_id_fkey"
            columns: ["driver_id"]
            isOneToOne: false
            referencedRelation: "driver_profiles"
            referencedColumns: ["user_id"]
          },
          {
            foreignKeyName: "financial_ledger_order_id_fkey"
            columns: ["order_id"]
            isOneToOne: false
            referencedRelation: "orders"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "financial_ledger_restaurant_id_fkey"
            columns: ["restaurant_id"]
            isOneToOne: false
            referencedRelation: "restaurants"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "financial_ledger_reversal_of_ledger_id_fkey"
            columns: ["reversal_of_ledger_id"]
            isOneToOne: false
            referencedRelation: "financial_ledger"
            referencedColumns: ["id"]
          },
        ]
      }
      map_places: {
        Row: {
          address_parts: NonNullable<Json>
          geom: unknown
          id: number
          imported_at: string
          name: string | null
          name_ar: string | null
          name_en: string | null
          osm_id: number
          osm_type: string
          place_type: string
          search_text: string
        }
        ComputedFields: never
        Insert: {
          address_parts?: NonNullable<Json>
          geom: unknown
          id?: never
          imported_at?: string
          name?: string | null
          name_ar?: string | null
          name_en?: string | null
          osm_id: number
          osm_type: string
          place_type: string
          search_text?: string
        }
        Update: {
          address_parts?: NonNullable<Json>
          geom?: unknown
          id?: never
          imported_at?: string
          name?: string | null
          name_ar?: string | null
          name_en?: string | null
          osm_id?: number
          osm_type?: string
          place_type?: string
          search_text?: string
        }
        Relationships: []
      }
      map_road_edges: {
        Row: {
          cost: number
          geom: unknown
          highway: string
          id: number
          imported_at: string
          maxspeed_kph: number | null
          osm_way_id: number
          reverse_cost: number
          road_name: string | null
          segment_no: number
          source: number
          target: number
        }
        ComputedFields: never
        Insert: {
          cost: number
          geom: unknown
          highway: string
          id?: never
          imported_at?: string
          maxspeed_kph?: number | null
          osm_way_id: number
          reverse_cost: number
          road_name?: string | null
          segment_no?: number
          source: number
          target: number
        }
        Update: {
          cost?: number
          geom?: unknown
          highway?: string
          id?: never
          imported_at?: string
          maxspeed_kph?: number | null
          osm_way_id?: number
          reverse_cost?: number
          road_name?: string | null
          segment_no?: number
          source?: number
          target?: number
        }
        Relationships: []
      }
      map_road_nodes: {
        Row: {
          geom: unknown
          id: number
          imported_at: string
        }
        ComputedFields: never
        Insert: {
          geom: unknown
          id: number
          imported_at?: string
        }
        Update: {
          geom?: unknown
          id?: number
          imported_at?: string
        }
        Relationships: []
      }
      notifications: {
        Row: {
          body: string
          channel: string
          created_at: string
          id: string
          is_read: boolean
          related_order_id: string | null
          title: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          body: string
          channel?: string
          created_at?: string
          id?: string
          is_read?: boolean
          related_order_id?: string | null
          title: string
          user_id: string
        }
        Update: {
          body?: string
          channel?: string
          created_at?: string
          id?: string
          is_read?: boolean
          related_order_id?: string | null
          title?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "notifications_related_order_id_fkey"
            columns: ["related_order_id"]
            isOneToOne: false
            referencedRelation: "orders"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "notifications_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      order_idempotency_keys: {
        Row: {
          created_at: string
          customer_id: string
          idempotency_key: string
          order_id: string | null
          request_hash: string
          response_json: Json | null
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          customer_id: string
          idempotency_key: string
          order_id?: string | null
          request_hash: string
          response_json?: Json | null
        }
        Update: {
          created_at?: string
          customer_id?: string
          idempotency_key?: string
          order_id?: string | null
          request_hash?: string
          response_json?: Json | null
        }
        Relationships: [
          {
            foreignKeyName: "order_idempotency_keys_customer_id_fkey"
            columns: ["customer_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "order_idempotency_keys_order_id_fkey"
            columns: ["order_id"]
            isOneToOne: false
            referencedRelation: "orders"
            referencedColumns: ["id"]
          },
        ]
      }
      order_items: {
        Row: {
          id: string
          item_notes: string | null
          line_total: number
          order_id: string
          product_id: string
          product_name_snapshot: string
          quantity: number
          selected_options_snapshot: NonNullable<Json>
          unit_price_snapshot: number
        }
        ComputedFields: never
        Insert: {
          id?: string
          item_notes?: string | null
          line_total: number
          order_id: string
          product_id: string
          product_name_snapshot: string
          quantity: number
          selected_options_snapshot?: NonNullable<Json>
          unit_price_snapshot: number
        }
        Update: {
          id?: string
          item_notes?: string | null
          line_total?: number
          order_id?: string
          product_id?: string
          product_name_snapshot?: string
          quantity?: number
          selected_options_snapshot?: NonNullable<Json>
          unit_price_snapshot?: number
        }
        Relationships: [
          {
            foreignKeyName: "order_items_order_id_fkey"
            columns: ["order_id"]
            isOneToOne: false
            referencedRelation: "orders"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "order_items_product_id_fkey"
            columns: ["product_id"]
            isOneToOne: false
            referencedRelation: "products"
            referencedColumns: ["id"]
          },
        ]
      }
      order_status_history: {
        Row: {
          changed_by_user_id: string | null
          created_at: string
          from_status: string | null
          id: string
          note: string | null
          order_id: string
          to_status: string
        }
        ComputedFields: never
        Insert: {
          changed_by_user_id?: string | null
          created_at?: string
          from_status?: string | null
          id?: string
          note?: string | null
          order_id: string
          to_status: string
        }
        Update: {
          changed_by_user_id?: string | null
          created_at?: string
          from_status?: string | null
          id?: string
          note?: string | null
          order_id?: string
          to_status?: string
        }
        Relationships: [
          {
            foreignKeyName: "order_status_history_changed_by_user_id_fkey"
            columns: ["changed_by_user_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "order_status_history_order_id_fkey"
            columns: ["order_id"]
            isOneToOne: false
            referencedRelation: "orders"
            referencedColumns: ["id"]
          },
        ]
      }
      orders: {
        Row: {
          cash_collected_from_customer: number
          commission_amount_c: number
          commission_rate_snapshot: number | null
          created_at: string
          customer_id: string
          customer_phone: string
          delivered_at: string | null
          delivery_address_text: string
          delivery_fee_d: number
          delivery_fee_paid_by: string
          delivery_location: unknown
          delivery_notes: string | null
          driver_id: string | null
          food_amount_f: number
          id: string
          is_commission_deducted: boolean
          is_delivery_completed: boolean
          order_number: string
          prep_minutes_estimate: number | null
          rejection_or_cancel_reason: string | null
          restaurant_id: string
          status: string
          total_customer_due: number
          updated_at: string
          zone_id: string
        }
        ComputedFields: never
        Insert: {
          cash_collected_from_customer?: number
          commission_amount_c?: number
          commission_rate_snapshot?: number | null
          created_at?: string
          customer_id: string
          customer_phone: string
          delivered_at?: string | null
          delivery_address_text: string
          delivery_fee_d: number
          delivery_fee_paid_by: string
          delivery_location: unknown
          delivery_notes?: string | null
          driver_id?: string | null
          food_amount_f: number
          id?: string
          is_commission_deducted?: boolean
          is_delivery_completed?: boolean
          order_number: string
          prep_minutes_estimate?: number | null
          rejection_or_cancel_reason?: string | null
          restaurant_id: string
          status: string
          total_customer_due: number
          updated_at?: string
          zone_id: string
        }
        Update: {
          cash_collected_from_customer?: number
          commission_amount_c?: number
          commission_rate_snapshot?: number | null
          created_at?: string
          customer_id?: string
          customer_phone?: string
          delivered_at?: string | null
          delivery_address_text?: string
          delivery_fee_d?: number
          delivery_fee_paid_by?: string
          delivery_location?: unknown
          delivery_notes?: string | null
          driver_id?: string | null
          food_amount_f?: number
          id?: string
          is_commission_deducted?: boolean
          is_delivery_completed?: boolean
          order_number?: string
          prep_minutes_estimate?: number | null
          rejection_or_cancel_reason?: string | null
          restaurant_id?: string
          status?: string
          total_customer_due?: number
          updated_at?: string
          zone_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "orders_customer_id_fkey"
            columns: ["customer_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "orders_driver_id_fkey"
            columns: ["driver_id"]
            isOneToOne: false
            referencedRelation: "driver_profiles"
            referencedColumns: ["user_id"]
          },
          {
            foreignKeyName: "orders_restaurant_id_fkey"
            columns: ["restaurant_id"]
            isOneToOne: false
            referencedRelation: "restaurants"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "orders_zone_id_fkey"
            columns: ["zone_id"]
            isOneToOne: false
            referencedRelation: "service_zones"
            referencedColumns: ["id"]
          },
        ]
      }
      permissions: {
        Row: {
          code: string
          description_ar: string
          id: number
        }
        ComputedFields: never
        Insert: {
          code: string
          description_ar: string
          id?: number
        }
        Update: {
          code?: string
          description_ar?: string
          id?: number
        }
        Relationships: []
      }
      platform_settings: {
        Row: {
          ban_policy: string | null
          cancellation_policy: string | null
          driver_offer_timeout_seconds: number
          id: number
          low_balance_warning_threshold: number | null
          maps_provider_mode: string
          official_currency_label: string | null
          otp_provider_mode: string
          refund_policy: string | null
          settlement_schedule_policy: string | null
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          ban_policy?: string | null
          cancellation_policy?: string | null
          driver_offer_timeout_seconds?: number
          id?: number
          low_balance_warning_threshold?: number | null
          maps_provider_mode?: string
          official_currency_label?: string | null
          otp_provider_mode?: string
          refund_policy?: string | null
          settlement_schedule_policy?: string | null
          updated_at?: string
        }
        Update: {
          ban_policy?: string | null
          cancellation_policy?: string | null
          driver_offer_timeout_seconds?: number
          id?: number
          low_balance_warning_threshold?: number | null
          maps_provider_mode?: string
          official_currency_label?: string | null
          otp_provider_mode?: string
          refund_policy?: string | null
          settlement_schedule_policy?: string | null
          updated_at?: string
        }
        Relationships: []
      }
      product_images: {
        Row: {
          id: string
          image_url: string
          product_id: string
          sort_order: number
        }
        ComputedFields: never
        Insert: {
          id?: string
          image_url: string
          product_id: string
          sort_order?: number
        }
        Update: {
          id?: string
          image_url?: string
          product_id?: string
          sort_order?: number
        }
        Relationships: [
          {
            foreignKeyName: "product_images_product_id_fkey"
            columns: ["product_id"]
            isOneToOne: false
            referencedRelation: "products"
            referencedColumns: ["id"]
          },
        ]
      }
      product_options: {
        Row: {
          extra_price: number
          id: string
          option_name_ar: string
          product_id: string
        }
        ComputedFields: never
        Insert: {
          extra_price?: number
          id?: string
          option_name_ar: string
          product_id: string
        }
        Update: {
          extra_price?: number
          id?: string
          option_name_ar?: string
          product_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "product_options_product_id_fkey"
            columns: ["product_id"]
            isOneToOne: false
            referencedRelation: "products"
            referencedColumns: ["id"]
          },
        ]
      }
      products: {
        Row: {
          category_id: string
          created_at: string
          description_ar: string
          id: string
          is_available: boolean
          is_deleted: boolean
          name_ar: string
          price: number
          restaurant_id: string
        }
        ComputedFields: never
        Insert: {
          category_id: string
          created_at?: string
          description_ar?: string
          id?: string
          is_available?: boolean
          is_deleted?: boolean
          name_ar: string
          price: number
          restaurant_id: string
        }
        Update: {
          category_id?: string
          created_at?: string
          description_ar?: string
          id?: string
          is_available?: boolean
          is_deleted?: boolean
          name_ar?: string
          price?: number
          restaurant_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "products_category_id_fkey"
            columns: ["category_id"]
            isOneToOne: false
            referencedRelation: "categories"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "products_restaurant_id_fkey"
            columns: ["restaurant_id"]
            isOneToOne: false
            referencedRelation: "restaurants"
            referencedColumns: ["id"]
          },
        ]
      }
      promotions: {
        Row: {
          created_at: string
          created_by_user_id: string
          details_ar: string
          discount_label: string
          ends_at: string
          id: string
          restaurant_id: string
          reviewed_by_user_id: string | null
          starts_at: string
          status: string
          title_ar: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          created_by_user_id: string
          details_ar: string
          discount_label: string
          ends_at: string
          id?: string
          restaurant_id: string
          reviewed_by_user_id?: string | null
          starts_at: string
          status: string
          title_ar: string
        }
        Update: {
          created_at?: string
          created_by_user_id?: string
          details_ar?: string
          discount_label?: string
          ends_at?: string
          id?: string
          restaurant_id?: string
          reviewed_by_user_id?: string | null
          starts_at?: string
          status?: string
          title_ar?: string
        }
        Relationships: [
          {
            foreignKeyName: "promotions_created_by_user_id_fkey"
            columns: ["created_by_user_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "promotions_restaurant_id_fkey"
            columns: ["restaurant_id"]
            isOneToOne: false
            referencedRelation: "restaurants"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "promotions_reviewed_by_user_id_fkey"
            columns: ["reviewed_by_user_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      refresh_sessions: {
        Row: {
          created_at: string
          expires_at: string
          id: string
          revoked_at: string | null
          token_hash: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          expires_at: string
          id?: string
          revoked_at?: string | null
          token_hash: string
          user_id: string
        }
        Update: {
          created_at?: string
          expires_at?: string
          id?: string
          revoked_at?: string | null
          token_hash?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "refresh_sessions_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      restaurant_settlements: {
        Row: {
          amount_paid: number
          created_at: string
          driver_id: string
          id: string
          notes: string
          recorded_by_user_id: string
          reference_number: string
          restaurant_id: string
        }
        ComputedFields: never
        Insert: {
          amount_paid: number
          created_at?: string
          driver_id: string
          id?: string
          notes: string
          recorded_by_user_id: string
          reference_number: string
          restaurant_id: string
        }
        Update: {
          amount_paid?: number
          created_at?: string
          driver_id?: string
          id?: string
          notes?: string
          recorded_by_user_id?: string
          reference_number?: string
          restaurant_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "restaurant_settlements_driver_id_fkey"
            columns: ["driver_id"]
            isOneToOne: false
            referencedRelation: "driver_profiles"
            referencedColumns: ["user_id"]
          },
          {
            foreignKeyName: "restaurant_settlements_recorded_by_user_id_fkey"
            columns: ["recorded_by_user_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "restaurant_settlements_restaurant_id_fkey"
            columns: ["restaurant_id"]
            isOneToOne: false
            referencedRelation: "restaurants"
            referencedColumns: ["id"]
          },
        ]
      }
      restaurant_staff: {
        Row: {
          created_at: string
          id: string
          is_active: boolean
          permissions_json: NonNullable<Json>
          restaurant_id: string
          staff_title: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          id?: string
          is_active?: boolean
          permissions_json?: NonNullable<Json>
          restaurant_id: string
          staff_title: string
          user_id: string
        }
        Update: {
          created_at?: string
          id?: string
          is_active?: boolean
          permissions_json?: NonNullable<Json>
          restaurant_id?: string
          staff_title?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "restaurant_staff_restaurant_id_fkey"
            columns: ["restaurant_id"]
            isOneToOne: false
            referencedRelation: "restaurants"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "restaurant_staff_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: true
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      restaurants: {
        Row: {
          address_text: string
          cover_image_url: string | null
          created_at: string
          deleted_at: string | null
          deleted_by_user_id: string | null
          delivery_fee: number
          delivery_fee_paid_by: string
          description_ar: string
          holiday_notes: string | null
          id: string
          is_temporarily_closed: boolean
          location: unknown
          logo_url: string | null
          min_order_amount: number
          name_ar: string
          owner_user_id: string
          status: string
          working_hours_json: NonNullable<Json>
          zone_id: string
        }
        ComputedFields: never
        Insert: {
          address_text: string
          cover_image_url?: string | null
          created_at?: string
          deleted_at?: string | null
          deleted_by_user_id?: string | null
          delivery_fee: number
          delivery_fee_paid_by: string
          description_ar: string
          holiday_notes?: string | null
          id?: string
          is_temporarily_closed?: boolean
          location: unknown
          logo_url?: string | null
          min_order_amount: number
          name_ar: string
          owner_user_id: string
          status: string
          working_hours_json?: NonNullable<Json>
          zone_id: string
        }
        Update: {
          address_text?: string
          cover_image_url?: string | null
          created_at?: string
          deleted_at?: string | null
          deleted_by_user_id?: string | null
          delivery_fee?: number
          delivery_fee_paid_by?: string
          description_ar?: string
          holiday_notes?: string | null
          id?: string
          is_temporarily_closed?: boolean
          location?: unknown
          logo_url?: string | null
          min_order_amount?: number
          name_ar?: string
          owner_user_id?: string
          status?: string
          working_hours_json?: NonNullable<Json>
          zone_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "restaurants_deleted_by_user_id_fkey"
            columns: ["deleted_by_user_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "restaurants_owner_user_id_fkey"
            columns: ["owner_user_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "restaurants_zone_id_fkey"
            columns: ["zone_id"]
            isOneToOne: false
            referencedRelation: "service_zones"
            referencedColumns: ["id"]
          },
        ]
      }
      reviews: {
        Row: {
          comment: string | null
          created_at: string
          customer_id: string
          id: string
          order_id: string
          rating: number
          restaurant_id: string
        }
        ComputedFields: never
        Insert: {
          comment?: string | null
          created_at?: string
          customer_id: string
          id?: string
          order_id: string
          rating: number
          restaurant_id: string
        }
        Update: {
          comment?: string | null
          created_at?: string
          customer_id?: string
          id?: string
          order_id?: string
          rating?: number
          restaurant_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "reviews_customer_id_fkey"
            columns: ["customer_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "reviews_order_id_fkey"
            columns: ["order_id"]
            isOneToOne: true
            referencedRelation: "orders"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "reviews_restaurant_id_fkey"
            columns: ["restaurant_id"]
            isOneToOne: false
            referencedRelation: "restaurants"
            referencedColumns: ["id"]
          },
        ]
      }
      roles: {
        Row: {
          code: string
          id: number
          name_ar: string
        }
        ComputedFields: never
        Insert: {
          code: string
          id?: number
          name_ar: string
        }
        Update: {
          code?: string
          id?: number
          name_ar?: string
        }
        Relationships: []
      }
      service_zones: {
        Row: {
          base_delivery_fee: number
          center_point: unknown
          city_name: string
          coverage_polygon: unknown
          created_at: string
          id: string
          is_active: boolean
          name_ar: string
        }
        ComputedFields: never
        Insert: {
          base_delivery_fee: number
          center_point: unknown
          city_name?: string
          coverage_polygon?: unknown
          created_at?: string
          id?: string
          is_active?: boolean
          name_ar: string
        }
        Update: {
          base_delivery_fee?: number
          center_point?: unknown
          city_name?: string
          coverage_polygon?: unknown
          created_at?: string
          id?: string
          is_active?: boolean
          name_ar?: string
        }
        Relationships: []
      }
      spatial_ref_sys: {
        Row: {
          auth_name: string | null
          auth_srid: number | null
          proj4text: string | null
          srid: number
          srtext: string | null
        }
        ComputedFields: never
        Insert: {
          auth_name?: string | null
          auth_srid?: number | null
          proj4text?: string | null
          srid: number
          srtext?: string | null
        }
        Update: {
          auth_name?: string | null
          auth_srid?: number | null
          proj4text?: string | null
          srid?: number
          srtext?: string | null
        }
        Relationships: []
      }
      topup_proofs: {
        Row: {
          id: string
          proof_file_url: string | null
          proof_reference: string
          topup_request_id: string
          uploaded_at: string
        }
        ComputedFields: never
        Insert: {
          id?: string
          proof_file_url?: string | null
          proof_reference: string
          topup_request_id: string
          uploaded_at?: string
        }
        Update: {
          id?: string
          proof_file_url?: string | null
          proof_reference?: string
          topup_request_id?: string
          uploaded_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "topup_proofs_topup_request_id_fkey"
            columns: ["topup_request_id"]
            isOneToOne: false
            referencedRelation: "topup_requests"
            referencedColumns: ["id"]
          },
        ]
      }
      topup_requests: {
        Row: {
          amount: number
          created_at: string
          driver_id: string
          id: string
          method: string
          review_reason: string | null
          reviewed_at: string | null
          reviewed_by_user_id: string | null
          status: string
        }
        ComputedFields: never
        Insert: {
          amount: number
          created_at?: string
          driver_id: string
          id?: string
          method: string
          review_reason?: string | null
          reviewed_at?: string | null
          reviewed_by_user_id?: string | null
          status: string
        }
        Update: {
          amount?: number
          created_at?: string
          driver_id?: string
          id?: string
          method?: string
          review_reason?: string | null
          reviewed_at?: string | null
          reviewed_by_user_id?: string | null
          status?: string
        }
        Relationships: [
          {
            foreignKeyName: "topup_requests_driver_id_fkey"
            columns: ["driver_id"]
            isOneToOne: false
            referencedRelation: "driver_profiles"
            referencedColumns: ["user_id"]
          },
          {
            foreignKeyName: "topup_requests_reviewed_by_user_id_fkey"
            columns: ["reviewed_by_user_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      user_roles: {
        Row: {
          assigned_at: string
          role_id: number
          user_id: string
        }
        ComputedFields: never
        Insert: {
          assigned_at?: string
          role_id: number
          user_id: string
        }
        Update: {
          assigned_at?: string
          role_id?: number
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "user_roles_role_id_fkey"
            columns: ["role_id"]
            isOneToOne: false
            referencedRelation: "roles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "user_roles_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "users"
            referencedColumns: ["id"]
          },
        ]
      }
      users: {
        Row: {
          created_at: string
          email: string
          full_name: string
          id: string
          is_active: boolean
          is_test_account: boolean
          is_verified: boolean
          password_hash: string | null
          phone: string
          two_factor_enabled: boolean
          two_factor_secret_enc: string | null
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          email: string
          full_name: string
          id?: string
          is_active?: boolean
          is_test_account?: boolean
          is_verified?: boolean
          password_hash?: string | null
          phone: string
          two_factor_enabled?: boolean
          two_factor_secret_enc?: string | null
          updated_at?: string
        }
        Update: {
          created_at?: string
          email?: string
          full_name?: string
          id?: string
          is_active?: boolean
          is_test_account?: boolean
          is_verified?: boolean
          password_hash?: string | null
          phone?: string
          two_factor_enabled?: boolean
          two_factor_secret_enc?: string | null
          updated_at?: string
        }
        Relationships: []
      }
      vehicles: {
        Row: {
          driver_id: string
          id: string
          is_active: boolean
          model_name: string
          plate_number: string
          vehicle_type: string
        }
        ComputedFields: never
        Insert: {
          driver_id: string
          id?: string
          is_active?: boolean
          model_name: string
          plate_number: string
          vehicle_type: string
        }
        Update: {
          driver_id?: string
          id?: string
          is_active?: boolean
          model_name?: string
          plate_number?: string
          vehicle_type?: string
        }
        Relationships: [
          {
            foreignKeyName: "vehicles_driver_id_fkey"
            columns: ["driver_id"]
            isOneToOne: false
            referencedRelation: "driver_profiles"
            referencedColumns: ["user_id"]
          },
        ]
      }
      wallet_transactions: {
        Row: {
          amount: number
          balance_after: number
          balance_before: number
          created_at: string
          driver_id: string
          id: string
          order_id: string | null
          reason: string
          tx_type: string
        }
        ComputedFields: never
        Insert: {
          amount: number
          balance_after: number
          balance_before: number
          created_at?: string
          driver_id: string
          id?: string
          order_id?: string | null
          reason: string
          tx_type: string
        }
        Update: {
          amount?: number
          balance_after?: number
          balance_before?: number
          created_at?: string
          driver_id?: string
          id?: string
          order_id?: string | null
          reason?: string
          tx_type?: string
        }
        Relationships: [
          {
            foreignKeyName: "wallet_transactions_driver_id_fkey"
            columns: ["driver_id"]
            isOneToOne: false
            referencedRelation: "driver_wallets"
            referencedColumns: ["driver_id"]
          },
          {
            foreignKeyName: "wallet_transactions_order_id_fkey"
            columns: ["order_id"]
            isOneToOne: false
            referencedRelation: "orders"
            referencedColumns: ["id"]
          },
        ]
      }
    }
    Views: {
      geography_columns: {
        Row: {
          coord_dimension: number | null
          f_geography_column: unknown
          f_table_catalog: unknown
          f_table_name: unknown
          f_table_schema: unknown
          srid: number | null
          type: string | null
        }
        ComputedFields: never
        Relationships: []
      }
      geometry_columns: {
        Row: {
          coord_dimension: number | null
          f_geometry_column: unknown
          f_table_catalog: string | null
          f_table_name: unknown
          f_table_schema: unknown
          srid: number | null
          type: string | null
        }
        ComputedFields: never
        Insert: {
          coord_dimension?: number | null
          f_geometry_column?: unknown
          f_table_catalog?: string | null
          f_table_name?: unknown
          f_table_schema?: unknown
          srid?: number | null
          type?: string | null
        }
        Update: {
          coord_dimension?: number | null
          f_geometry_column?: unknown
          f_table_catalog?: string | null
          f_table_name?: unknown
          f_table_schema?: unknown
          srid?: number | null
          type?: string | null
        }
        Relationships: []
      }
    }
    Functions: {
      _postgis_deprecate: {
        Args: { newname: string; oldname: string; version: string }
        Returns: undefined
      }
      _postgis_index_extent: {
        Args: { col: string; tbl: unknown }
        Returns: unknown
      }
      _postgis_pgsql_version: {
        Args: Record<PropertyKey, never>
        Returns: string
      }
      _postgis_scripts_pgsql_version: {
        Args: Record<PropertyKey, never>
        Returns: string
      }
      _postgis_selectivity: {
        Args: { att_name: string; geom: unknown; mode?: string; tbl: unknown }
        Returns: number
      }
      _postgis_stats: {
        Args: { ""?: string; att_name: string; tbl: unknown }
        Returns: string
      }
      _st_3dintersects: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      _st_contains: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      _st_containsproperly: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      _st_coveredby:
        | { Args: { geog1: unknown; geog2: unknown }; Returns: boolean }
        | { Args: { geom1: unknown; geom2: unknown }; Returns: boolean }
      _st_covers:
        | { Args: { geog1: unknown; geog2: unknown }; Returns: boolean }
        | { Args: { geom1: unknown; geom2: unknown }; Returns: boolean }
      _st_crosses: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      _st_dwithin: {
        Args: {
          geog1: unknown
          geog2: unknown
          tolerance: number
          use_spheroid?: boolean
        }
        Returns: boolean
      }
      _st_equals: { Args: { geom1: unknown; geom2: unknown }; Returns: boolean }
      _st_intersects: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      _st_linecrossingdirection: {
        Args: { line1: unknown; line2: unknown }
        Returns: number
      }
      _st_longestline: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: unknown
      }
      _st_maxdistance: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: number
      }
      _st_orderingequals: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      _st_overlaps: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      _st_sortablehash: { Args: { geom: unknown }; Returns: number }
      _st_touches: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      _st_voronoi: {
        Args: {
          clip?: unknown
          g1: unknown
          return_polygons?: boolean
          tolerance?: number
        }
        Returns: unknown
      }
      _st_within: { Args: { geom1: unknown; geom2: unknown }; Returns: boolean }
      addauth: { Args: { "": string }; Returns: boolean }
      addgeometrycolumn:
        | {
            Args: {
              catalog_name: string
              column_name: string
              new_dim: number
              new_srid_in: number
              new_type: string
              schema_name: string
              table_name: string
              use_typmod?: boolean
            }
            Returns: string
          }
        | {
            Args: {
              column_name: string
              new_dim: number
              new_srid: number
              new_type: string
              schema_name: string
              table_name: string
              use_typmod?: boolean
            }
            Returns: string
          }
        | {
            Args: {
              column_name: string
              new_dim: number
              new_srid: number
              new_type: string
              table_name: string
              use_typmod?: boolean
            }
            Returns: string
          }
      claim_preprovisioned_wasel_profile: {
        Args: { p_invite_token: string }
        Returns: Json
      }
      disablelongtransactions: {
        Args: Record<PropertyKey, never>
        Returns: string
      }
      dropgeometrycolumn:
        | {
            Args: {
              catalog_name: string
              column_name: string
              schema_name: string
              table_name: string
            }
            Returns: string
          }
        | {
            Args: {
              column_name: string
              schema_name: string
              table_name: string
            }
            Returns: string
          }
        | { Args: { column_name: string; table_name: string }; Returns: string }
      dropgeometrytable:
        | {
            Args: {
              catalog_name: string
              schema_name: string
              table_name: string
            }
            Returns: string
          }
        | { Args: { schema_name: string; table_name: string }; Returns: string }
        | { Args: { table_name: string }; Returns: string }
      enablelongtransactions: {
        Args: Record<PropertyKey, never>
        Returns: string
      }
      equals: { Args: { geom1: unknown; geom2: unknown }; Returns: boolean }
      geometry: { Args: { "": string }; Returns: unknown }
      geometry_above: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      geometry_below: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      geometry_cmp: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: number
      }
      geometry_contained_3d: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      geometry_contains: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      geometry_contains_3d: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      geometry_distance_box: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: number
      }
      geometry_distance_centroid: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: number
      }
      geometry_eq: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      geometry_ge: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      geometry_gt: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      geometry_le: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      geometry_left: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      geometry_lt: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      geometry_overabove: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      geometry_overbelow: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      geometry_overlaps: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      geometry_overlaps_3d: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      geometry_overleft: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      geometry_overright: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      geometry_right: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      geometry_same: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      geometry_same_3d: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      geometry_within: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      geomfromewkt: { Args: { "": string }; Returns: unknown }
      gettransactionid: { Args: Record<PropertyKey, never>; Returns: unknown }
      longtransactionsenabled: {
        Args: Record<PropertyKey, never>
        Returns: boolean
      }
      populate_geometry_columns:
        | { Args: { tbl_oid: unknown; use_typmod?: boolean }; Returns: number }
        | { Args: { use_typmod?: boolean }; Returns: string }
      postgis_constraint_dims: {
        Args: { geomcolumn: string; geomschema: string; geomtable: string }
        Returns: number
      }
      postgis_constraint_srid: {
        Args: { geomcolumn: string; geomschema: string; geomtable: string }
        Returns: number
      }
      postgis_constraint_type: {
        Args: { geomcolumn: string; geomschema: string; geomtable: string }
        Returns: string
      }
      postgis_extensions_upgrade: {
        Args: Record<PropertyKey, never>
        Returns: string
      }
      postgis_full_version: {
        Args: Record<PropertyKey, never>
        Returns: string
      }
      postgis_geos_version: {
        Args: Record<PropertyKey, never>
        Returns: string
      }
      postgis_lib_build_date: {
        Args: Record<PropertyKey, never>
        Returns: string
      }
      postgis_lib_revision: {
        Args: Record<PropertyKey, never>
        Returns: string
      }
      postgis_lib_version: { Args: Record<PropertyKey, never>; Returns: string }
      postgis_libjson_version: {
        Args: Record<PropertyKey, never>
        Returns: string
      }
      postgis_liblwgeom_version: {
        Args: Record<PropertyKey, never>
        Returns: string
      }
      postgis_libprotobuf_version: {
        Args: Record<PropertyKey, never>
        Returns: string
      }
      postgis_libxml_version: {
        Args: Record<PropertyKey, never>
        Returns: string
      }
      postgis_proj_version: {
        Args: Record<PropertyKey, never>
        Returns: string
      }
      postgis_scripts_build_date: {
        Args: Record<PropertyKey, never>
        Returns: string
      }
      postgis_scripts_installed: {
        Args: Record<PropertyKey, never>
        Returns: string
      }
      postgis_scripts_released: {
        Args: Record<PropertyKey, never>
        Returns: string
      }
      postgis_svn_version: { Args: Record<PropertyKey, never>; Returns: string }
      postgis_type_name: {
        Args: {
          coord_dimension: number
          geomname: string
          use_new_name?: boolean
        }
        Returns: string
      }
      postgis_version: { Args: Record<PropertyKey, never>; Returns: string }
      postgis_wagyu_version: {
        Args: Record<PropertyKey, never>
        Returns: string
      }
      st_3dclosestpoint: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: unknown
      }
      st_3ddistance: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: number
      }
      st_3dintersects: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      st_3dlongestline: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: unknown
      }
      st_3dmakebox: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: unknown
      }
      st_3dmaxdistance: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: number
      }
      st_3dshortestline: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: unknown
      }
      st_addpoint: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: unknown
      }
      st_angle:
        | { Args: { line1: unknown; line2: unknown }; Returns: number }
        | {
            Args: { pt1: unknown; pt2: unknown; pt3: unknown; pt4?: unknown }
            Returns: number
          }
      st_area:
        | { Args: { geog: unknown; use_spheroid?: boolean }; Returns: number }
        | { Args: { "": string }; Returns: number }
      st_asencodedpolyline: {
        Args: { geom: unknown; nprecision?: number }
        Returns: string
      }
      st_asewkt: { Args: { "": string }; Returns: string }
      st_asgeojson:
        | {
            Args: { geog: unknown; maxdecimaldigits?: number; options?: number }
            Returns: string
          }
        | {
            Args: { geom: unknown; maxdecimaldigits?: number; options?: number }
            Returns: string
          }
        | {
            Args: {
              geom_column?: string
              maxdecimaldigits?: number
              pretty_bool?: boolean
              r: Record<string, unknown>
            }
            Returns: string
          }
        | { Args: { "": string }; Returns: string }
      st_asgml:
        | {
            Args: {
              geog: unknown
              id?: string
              maxdecimaldigits?: number
              nprefix?: string
              options?: number
            }
            Returns: string
          }
        | {
            Args: { geom: unknown; maxdecimaldigits?: number; options?: number }
            Returns: string
          }
        | { Args: { "": string }; Returns: string }
        | {
            Args: {
              geog: unknown
              id?: string
              maxdecimaldigits?: number
              nprefix?: string
              options?: number
              version: number
            }
            Returns: string
          }
        | {
            Args: {
              geom: unknown
              id?: string
              maxdecimaldigits?: number
              nprefix?: string
              options?: number
              version: number
            }
            Returns: string
          }
      st_askml:
        | {
            Args: { geog: unknown; maxdecimaldigits?: number; nprefix?: string }
            Returns: string
          }
        | {
            Args: { geom: unknown; maxdecimaldigits?: number; nprefix?: string }
            Returns: string
          }
        | { Args: { "": string }; Returns: string }
      st_aslatlontext: {
        Args: { geom: unknown; tmpl?: string }
        Returns: string
      }
      st_asmarc21: { Args: { format?: string; geom: unknown }; Returns: string }
      st_asmvtgeom: {
        Args: {
          bounds: unknown
          buffer?: number
          clip_geom?: boolean
          extent?: number
          geom: unknown
        }
        Returns: unknown
      }
      st_assvg:
        | {
            Args: { geog: unknown; maxdecimaldigits?: number; rel?: number }
            Returns: string
          }
        | {
            Args: { geom: unknown; maxdecimaldigits?: number; rel?: number }
            Returns: string
          }
        | { Args: { "": string }; Returns: string }
      st_astext: { Args: { "": string }; Returns: string }
      st_astwkb:
        | {
            Args: {
              geom: unknown
              prec?: number
              prec_m?: number
              prec_z?: number
              with_boxes?: boolean
              with_sizes?: boolean
            }
            Returns: string
          }
        | {
            Args: {
              geom: unknown[]
              ids: number[]
              prec?: number
              prec_m?: number
              prec_z?: number
              with_boxes?: boolean
              with_sizes?: boolean
            }
            Returns: string
          }
      st_asx3d: {
        Args: { geom: unknown; maxdecimaldigits?: number; options?: number }
        Returns: string
      }
      st_azimuth:
        | { Args: { geog1: unknown; geog2: unknown }; Returns: number }
        | { Args: { geom1: unknown; geom2: unknown }; Returns: number }
      st_boundingdiagonal: {
        Args: { fits?: boolean; geom: unknown }
        Returns: unknown
      }
      st_buffer:
        | {
            Args: { geom: unknown; options?: string; radius: number }
            Returns: unknown
          }
        | {
            Args: { geom: unknown; quadsegs: number; radius: number }
            Returns: unknown
          }
      st_centroid: { Args: { "": string }; Returns: unknown }
      st_clipbybox2d: {
        Args: { box: unknown; geom: unknown }
        Returns: unknown
      }
      st_closestpoint: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: unknown
      }
      st_collect: { Args: { geom1: unknown; geom2: unknown }; Returns: unknown }
      st_concavehull: {
        Args: {
          param_allow_holes?: boolean
          param_geom: unknown
          param_pctconvex: number
        }
        Returns: unknown
      }
      st_contains: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      st_containsproperly: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      st_coorddim: { Args: { geometry: unknown }; Returns: number }
      st_coveredby:
        | { Args: { geog1: unknown; geog2: unknown }; Returns: boolean }
        | { Args: { geom1: unknown; geom2: unknown }; Returns: boolean }
      st_covers:
        | { Args: { geog1: unknown; geog2: unknown }; Returns: boolean }
        | { Args: { geom1: unknown; geom2: unknown }; Returns: boolean }
      st_crosses: { Args: { geom1: unknown; geom2: unknown }; Returns: boolean }
      st_curvetoline: {
        Args: { flags?: number; geom: unknown; tol?: number; toltype?: number }
        Returns: unknown
      }
      st_delaunaytriangles: {
        Args: { flags?: number; g1: unknown; tolerance?: number }
        Returns: unknown
      }
      st_difference: {
        Args: { geom1: unknown; geom2: unknown; gridsize?: number }
        Returns: unknown
      }
      st_disjoint: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      st_distance:
        | {
            Args: { geog1: unknown; geog2: unknown; use_spheroid?: boolean }
            Returns: number
          }
        | { Args: { geom1: unknown; geom2: unknown }; Returns: number }
      st_distancesphere:
        | { Args: { geom1: unknown; geom2: unknown }; Returns: number }
        | {
            Args: { geom1: unknown; geom2: unknown; radius: number }
            Returns: number
          }
      st_distancespheroid: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: number
      }
      st_dwithin: {
        Args: {
          geog1: unknown
          geog2: unknown
          tolerance: number
          use_spheroid?: boolean
        }
        Returns: boolean
      }
      st_equals: { Args: { geom1: unknown; geom2: unknown }; Returns: boolean }
      st_expand:
        | { Args: { box: unknown; dx: number; dy: number }; Returns: unknown }
        | {
            Args: { box: unknown; dx: number; dy: number; dz?: number }
            Returns: unknown
          }
        | {
            Args: {
              dm?: number
              dx: number
              dy: number
              dz?: number
              geom: unknown
            }
            Returns: unknown
          }
      st_force3d: { Args: { geom: unknown; zvalue?: number }; Returns: unknown }
      st_force3dm: {
        Args: { geom: unknown; mvalue?: number }
        Returns: unknown
      }
      st_force3dz: {
        Args: { geom: unknown; zvalue?: number }
        Returns: unknown
      }
      st_force4d: {
        Args: { geom: unknown; mvalue?: number; zvalue?: number }
        Returns: unknown
      }
      st_generatepoints:
        | { Args: { area: unknown; npoints: number }; Returns: unknown }
        | {
            Args: { area: unknown; npoints: number; seed: number }
            Returns: unknown
          }
      st_geogfromtext: { Args: { "": string }; Returns: unknown }
      st_geographyfromtext: { Args: { "": string }; Returns: unknown }
      st_geohash:
        | { Args: { geog: unknown; maxchars?: number }; Returns: string }
        | { Args: { geom: unknown; maxchars?: number }; Returns: string }
      st_geomcollfromtext: { Args: { "": string }; Returns: unknown }
      st_geometricmedian: {
        Args: {
          fail_if_not_converged?: boolean
          g: unknown
          max_iter?: number
          tolerance?: number
        }
        Returns: unknown
      }
      st_geometryfromtext: { Args: { "": string }; Returns: unknown }
      st_geomfromewkt: { Args: { "": string }; Returns: unknown }
      st_geomfromgeojson:
        | { Args: { "": Json }; Returns: unknown }
        | { Args: { "": Json }; Returns: unknown }
        | { Args: { "": string }; Returns: unknown }
      st_geomfromgml: { Args: { "": string }; Returns: unknown }
      st_geomfromkml: { Args: { "": string }; Returns: unknown }
      st_geomfrommarc21: { Args: { marc21xml: string }; Returns: unknown }
      st_geomfromtext: { Args: { "": string }; Returns: unknown }
      st_gmltosql: { Args: { "": string }; Returns: unknown }
      st_hasarc: { Args: { geometry: unknown }; Returns: boolean }
      st_hausdorffdistance: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: number
      }
      st_hexagon: {
        Args: { cell_i: number; cell_j: number; origin?: unknown; size: number }
        Returns: unknown
      }
      st_hexagongrid: {
        Args: { bounds: unknown; size: number }
        Returns: Record<string, unknown>[]
      }
      st_interpolatepoint: {
        Args: { line: unknown; point: unknown }
        Returns: number
      }
      st_intersection: {
        Args: { geom1: unknown; geom2: unknown; gridsize?: number }
        Returns: unknown
      }
      st_intersects:
        | { Args: { geog1: unknown; geog2: unknown }; Returns: boolean }
        | { Args: { geom1: unknown; geom2: unknown }; Returns: boolean }
      st_isvaliddetail: {
        Args: { flags?: number; geom: unknown }
        Returns: Database["public"]["CompositeTypes"]["valid_detail"]
        SetofOptions: {
          from: "*"
          to: "valid_detail"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      st_length:
        | { Args: { geog: unknown; use_spheroid?: boolean }; Returns: number }
        | { Args: { "": string }; Returns: number }
      st_letters: { Args: { font?: Json; letters: string }; Returns: unknown }
      st_linecrossingdirection: {
        Args: { line1: unknown; line2: unknown }
        Returns: number
      }
      st_linefromencodedpolyline: {
        Args: { nprecision?: number; txtin: string }
        Returns: unknown
      }
      st_linefromtext: { Args: { "": string }; Returns: unknown }
      st_linelocatepoint: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: number
      }
      st_linetocurve: { Args: { geometry: unknown }; Returns: unknown }
      st_locatealong: {
        Args: { geometry: unknown; leftrightoffset?: number; measure: number }
        Returns: unknown
      }
      st_locatebetween: {
        Args: {
          frommeasure: number
          geometry: unknown
          leftrightoffset?: number
          tomeasure: number
        }
        Returns: unknown
      }
      st_locatebetweenelevations: {
        Args: { fromelevation: number; geometry: unknown; toelevation: number }
        Returns: unknown
      }
      st_longestline: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: unknown
      }
      st_makebox2d: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: unknown
      }
      st_makeline: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: unknown
      }
      st_makevalid: {
        Args: { geom: unknown; params: string }
        Returns: unknown
      }
      st_maxdistance: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: number
      }
      st_minimumboundingcircle: {
        Args: { inputgeom: unknown; segs_per_quarter?: number }
        Returns: unknown
      }
      st_mlinefromtext: { Args: { "": string }; Returns: unknown }
      st_mpointfromtext: { Args: { "": string }; Returns: unknown }
      st_mpolyfromtext: { Args: { "": string }; Returns: unknown }
      st_multilinestringfromtext: { Args: { "": string }; Returns: unknown }
      st_multipointfromtext: { Args: { "": string }; Returns: unknown }
      st_multipolygonfromtext: { Args: { "": string }; Returns: unknown }
      st_node: { Args: { g: unknown }; Returns: unknown }
      st_normalize: { Args: { geom: unknown }; Returns: unknown }
      st_offsetcurve: {
        Args: { distance: number; line: unknown; params?: string }
        Returns: unknown
      }
      st_orderingequals: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      st_overlaps: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      st_perimeter: {
        Args: { geog: unknown; use_spheroid?: boolean }
        Returns: number
      }
      st_pointfromtext: { Args: { "": string }; Returns: unknown }
      st_pointm: {
        Args: {
          mcoordinate: number
          srid?: number
          xcoordinate: number
          ycoordinate: number
        }
        Returns: unknown
      }
      st_pointz: {
        Args: {
          srid?: number
          xcoordinate: number
          ycoordinate: number
          zcoordinate: number
        }
        Returns: unknown
      }
      st_pointzm: {
        Args: {
          mcoordinate: number
          srid?: number
          xcoordinate: number
          ycoordinate: number
          zcoordinate: number
        }
        Returns: unknown
      }
      st_polyfromtext: { Args: { "": string }; Returns: unknown }
      st_polygonfromtext: { Args: { "": string }; Returns: unknown }
      st_project: {
        Args: { azimuth: number; distance: number; geog: unknown }
        Returns: unknown
      }
      st_quantizecoordinates: {
        Args: {
          g: unknown
          prec_m?: number
          prec_x: number
          prec_y?: number
          prec_z?: number
        }
        Returns: unknown
      }
      st_reduceprecision: {
        Args: { geom: unknown; gridsize: number }
        Returns: unknown
      }
      st_relate: { Args: { geom1: unknown; geom2: unknown }; Returns: string }
      st_removerepeatedpoints: {
        Args: { geom: unknown; tolerance?: number }
        Returns: unknown
      }
      st_segmentize: {
        Args: { geog: unknown; max_segment_length: number }
        Returns: unknown
      }
      st_setsrid:
        | { Args: { geog: unknown; srid: number }; Returns: unknown }
        | { Args: { geom: unknown; srid: number }; Returns: unknown }
      st_sharedpaths: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: unknown
      }
      st_shortestline: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: unknown
      }
      st_simplifypolygonhull: {
        Args: { geom: unknown; is_outer?: boolean; vertex_fraction: number }
        Returns: unknown
      }
      st_split: { Args: { geom1: unknown; geom2: unknown }; Returns: unknown }
      st_square: {
        Args: { cell_i: number; cell_j: number; origin?: unknown; size: number }
        Returns: unknown
      }
      st_squaregrid: {
        Args: { bounds: unknown; size: number }
        Returns: Record<string, unknown>[]
      }
      st_srid:
        | { Args: { geog: unknown }; Returns: number }
        | { Args: { geom: unknown }; Returns: number }
      st_subdivide: {
        Args: { geom: unknown; gridsize?: number; maxvertices?: number }
        Returns: unknown[]
      }
      st_swapordinates: {
        Args: { geom: unknown; ords: unknown }
        Returns: unknown
      }
      st_symdifference: {
        Args: { geom1: unknown; geom2: unknown; gridsize?: number }
        Returns: unknown
      }
      st_symmetricdifference: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: unknown
      }
      st_tileenvelope: {
        Args: {
          bounds?: unknown
          margin?: number
          x: number
          y: number
          zoom: number
        }
        Returns: unknown
      }
      st_touches: { Args: { geom1: unknown; geom2: unknown }; Returns: boolean }
      st_transform:
        | {
            Args: { from_proj: string; geom: unknown; to_proj: string }
            Returns: unknown
          }
        | {
            Args: { from_proj: string; geom: unknown; to_srid: number }
            Returns: unknown
          }
        | { Args: { geom: unknown; to_proj: string }; Returns: unknown }
      st_triangulatepolygon: { Args: { g1: unknown }; Returns: unknown }
      st_union:
        | { Args: { geom1: unknown; geom2: unknown }; Returns: unknown }
        | {
            Args: { geom1: unknown; geom2: unknown; gridsize: number }
            Returns: unknown
          }
      st_voronoilines: {
        Args: { extend_to?: unknown; g1: unknown; tolerance?: number }
        Returns: unknown
      }
      st_voronoipolygons: {
        Args: { extend_to?: unknown; g1: unknown; tolerance?: number }
        Returns: unknown
      }
      st_within: { Args: { geom1: unknown; geom2: unknown }; Returns: boolean }
      st_wkbtosql: { Args: { wkb: string }; Returns: unknown }
      st_wkttosql: { Args: { "": string }; Returns: unknown }
      st_wrapx: {
        Args: { geom: unknown; move: number; wrap: number }
        Returns: unknown
      }
      unlockrows: { Args: { "": string }; Returns: number }
      updategeometrysrid: {
        Args: {
          catalogn_name: string
          column_name: string
          new_srid_in: number
          schema_name: string
          table_name: string
        }
        Returns: string
      }
      wasel_admin_dashboard_kpis: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      wasel_admin_list_unlinked_profiles: {
        Args: Record<PropertyKey, never>
        Returns: {
          app_user_id: string
          email: string
          full_name: string
          phone: string
          roles: Json
        }[]
      }
      wasel_admin_resolve_complaint: {
        Args: {
          p_complaint_id: string
          p_resolution_note: string
          p_status: string
        }
        Returns: Json
      }
      wasel_admin_restore_restaurant: {
        Args: { p_reason: string; p_restaurant_id: string }
        Returns: Json
      }
      wasel_admin_review_driver: {
        Args: {
          p_approve: boolean
          p_driver_id: string
          p_reason: string
          p_zone_id: string
        }
        Returns: Json
      }
      wasel_admin_review_restaurant: {
        Args: { p_decision: string; p_reason: string; p_restaurant_id: string }
        Returns: Json
      }
      wasel_admin_soft_delete_restaurant: {
        Args: { p_reason: string; p_restaurant_id: string }
        Returns: Json
      }
      wasel_admin_update_platform_settings: {
        Args: {
          p_driver_offer_timeout_seconds: number
          p_low_balance_warning_threshold: number
          p_reason: string
        }
        Returns: Json
      }
      wasel_admin_update_restaurant_location: {
        Args: {
          p_lat: number
          p_lng: number
          p_reason: string
          p_restaurant_id: string
        }
        Returns: Json
      }
      wasel_admin_upsert_service_zone: {
        Args: {
          p_base_delivery_fee: number
          p_center_lat: number
          p_center_lng: number
          p_city_name: string
          p_is_active: boolean
          p_name_ar: string
          p_polygon_geojson: string
          p_zone_id: string
        }
        Returns: Json
      }
      wasel_assign_driver: {
        Args: { p_driver_id: string; p_order_id: string }
        Returns: Json
      }
      wasel_claim_first_super_admin: {
        Args: { p_bootstrap_token: string }
        Returns: Json
      }
      wasel_client_map_route: {
        Args: {
          p_from_lat: number
          p_from_lng: number
          p_to_lat: number
          p_to_lng: number
        }
        Returns: {
          distance_m: number
          duration_s: number
          route_geojson: Json
          snap_from_m: number
          snap_to_m: number
        }[]
      }
      wasel_complete_delivery: {
        Args: { p_cash_collected: string; p_order_id: string }
        Returns: Json
      }
      wasel_create_complaint: {
        Args: {
          p_category: string
          p_description: string
          p_order_id: string
          p_priority: string
        }
        Returns: Json
      }
      wasel_create_order: {
        Args: {
          p_address_text: string
          p_delivery_notes: string
          p_idempotency_key: string
          p_items: Json
          p_lat: number
          p_lng: number
          p_phone: string
          p_restaurant_id: string
          p_zone_id: string
        }
        Returns: Json
      }
      wasel_decline_driver_offer: {
        Args: { p_order_id: string; p_reason: string }
        Returns: Json
      }
      wasel_import_map_places: { Args: { p_features: Json }; Returns: number }
      wasel_import_map_road_edge_batch: {
        Args: { p_edges: Json }
        Returns: number
      }
      wasel_issue_profile_claim_invite: {
        Args: {
          p_actor_auth_user_id: string
          p_app_user_id: string
          p_expires_at: string
          p_token_hash: string
        }
        Returns: Json
      }
      wasel_map_reverse_lookup: {
        Args: { p_lat: number; p_lng: number; p_radius_m?: number }
        Returns: {
          address_parts: Json
          distance_m: number
          id: number
          name: string
          name_ar: string
          name_en: string
          place_type: string
        }[]
      }
      wasel_map_route: {
        Args: {
          p_from_lat: number
          p_from_lng: number
          p_max_snap_m?: number
          p_to_lat: number
          p_to_lng: number
        }
        Returns: {
          distance_m: number
          duration_s: number
          route_geojson: Json
          snap_from_m: number
          snap_to_m: number
        }[]
      }
      wasel_map_search_places: {
        Args: {
          p_center_lat?: number
          p_center_lng?: number
          p_limit?: number
          p_query: string
        }
        Returns: {
          address_parts: Json
          id: number
          latitude: number
          longitude: number
          name: string
          name_ar: string
          name_en: string
          place_type: string
        }[]
      }
      wasel_order_driver_location: {
        Args: { p_order_id: string }
        Returns: Json
      }
      wasel_order_route: {
        Args: { p_auth_user_id: string; p_order_id: string }
        Returns: {
          distance_m: number
          duration_s: number
          route_geojson: Json
          snap_from_m: number
          snap_to_m: number
        }[]
      }
      wasel_order_tracking_snapshot: {
        Args: { p_order_id: string }
        Returns: Json
      }
      wasel_post_ledger_reversal: {
        Args: { p_original_ledger_id: string; p_reason: string }
        Returns: Json
      }
      wasel_record_driver_location: {
        Args: { p_lat: number; p_lng: number }
        Returns: Json
      }
      wasel_record_restaurant_settlement: {
        Args: {
          p_driver_id: string
          p_notes: string
          p_receivable_ids: string[]
          p_reference_number: string
          p_restaurant_id: string
        }
        Returns: Json
      }
      wasel_refresh_map_road_nodes: {
        Args: Record<PropertyKey, never>
        Returns: number
      }
      wasel_request_driver_topup: {
        Args: {
          p_amount: number
          p_method: string
          p_proof_file_url?: string
          p_proof_reference: string
        }
        Returns: Json
      }
      wasel_review_topup_request: {
        Args: {
          p_approve: boolean
          p_reason: string
          p_topup_request_id: string
        }
        Returns: Json
      }
      wasel_set_driver_online: { Args: { p_is_online: boolean }; Returns: Json }
      wasel_set_restaurant_availability: {
        Args: { p_is_temporarily_closed: boolean; p_restaurant_id: string }
        Returns: Json
      }
      wasel_submit_restaurant_application: {
        Args: {
          p_address_text: string
          p_delivery_fee: number
          p_delivery_fee_paid_by: string
          p_description_ar: string
          p_lat: number
          p_lng: number
          p_min_order_amount: number
          p_name_ar: string
          p_zone_id: string
        }
        Returns: Json
      }
      wasel_transition_order_status: {
        Args: {
          p_order_id: string
          p_prep_minutes?: number
          p_reason?: string
          p_target_status: string
        }
        Returns: Json
      }
      wasel_update_commission_rate: {
        Args: { p_new_rate_percent: number; p_reason: string }
        Returns: Json
      }
      wasel_update_my_phone: { Args: { p_phone: string }; Returns: Json }
      wasel_update_restaurant_profile: {
        Args: {
          p_address_text: string
          p_cover_path: string
          p_delivery_fee: number
          p_delivery_fee_paid_by: string
          p_description_ar: string
          p_holiday_notes: string
          p_logo_path: string
          p_min_order_amount: number
          p_name_ar: string
          p_restaurant_id: string
          p_working_hours: Json
        }
        Returns: Json
      }
    }
    Enums: {
      [_ in never]: never
    }
    CompositeTypes: {
      geometry_dump: {
        path: number[] | null
        geom: unknown
      }
      valid_detail: {
        valid: boolean | null
        reason: string | null
        location: unknown
      }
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
