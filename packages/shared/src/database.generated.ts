export type Json = string | number | boolean | null | { [key: string]: Json | undefined } | Json[];

export type Database = {
  admin_api: {
    Tables: {
      [_ in never]: never;
    };
    Views: {
      [_ in never]: never;
    };
    Functions: {
      add_beta_testers: { Args: { p_phones: string[] }; Returns: number };
      change_phone: {
        Args: { p_member: string; p_new_phone: string };
        Returns: Json;
      };
      claim_emails: { Args: { p_limit: number }; Returns: Json };
      claim_founder_alerts: { Args: { p_limit: number }; Returns: Json };
      claim_pushes: { Args: { p_limit: number }; Returns: Json };
      confirm_recovery_email_change: {
        Args: { p_change: string; p_member: string };
        Returns: Json;
      };
      finish_emails: { Args: { p_messages: number[] }; Returns: number };
      finish_founder_alerts: { Args: { p_messages: number[] }; Returns: number };
      finish_pushes: { Args: { p_messages: number[] }; Returns: number };
      mark_cohort: {
        Args: { p_cohort: string; p_member: string; p_reason: string };
        Returns: Json;
      };
      remove_beta_testers: { Args: { p_phones: string[] }; Returns: number };
      remove_push_tokens: { Args: { p_tokens: string[] }; Returns: number };
      set_burst_mode: {
        Args: { p_mode: string; p_reason: string };
        Returns: Json;
      };
      sign_in_gate: {
        Args: { p_install_id: string; p_member: string };
        Returns: Json;
      };
      sms_allowed: { Args: { p_phone: string }; Returns: boolean };
      verify_sign_in_email_code: {
        Args: {
          p_check: string;
          p_code: string;
          p_install_id: string;
          p_member: string;
        };
        Returns: Json;
      };
    };
    Enums: {
      [_ in never]: never;
    };
    CompositeTypes: {
      [_ in never]: never;
    };
  };
  analytics: {
    Tables: {
      events: {
        Row: {
          analytics_id: string | null;
          at: string | null;
          cohort: string | null;
          id: number;
          name: string;
          on_date: string;
          props: Json;
        };
        Insert: {
          analytics_id?: string | null;
          at?: string | null;
          cohort?: string | null;
          id?: never;
          name: string;
          on_date: string;
          props?: Json;
        };
        Update: {
          analytics_id?: string | null;
          at?: string | null;
          cohort?: string | null;
          id?: never;
          name?: string;
          on_date?: string;
          props?: Json;
        };
        Relationships: [];
      };
      settings: {
        Row: {
          exact_times: boolean;
          id: boolean;
        };
        Insert: {
          exact_times?: boolean;
          id?: boolean;
        };
        Update: {
          exact_times?: boolean;
          id?: boolean;
        };
        Relationships: [];
      };
      weekly_reports: {
        Row: {
          made_at: string;
          report: Json;
          week_end: string;
        };
        Insert: {
          made_at?: string;
          report: Json;
          week_end: string;
        };
        Update: {
          made_at?: string;
          report?: Json;
          week_end?: string;
        };
        Relationships: [];
      };
    };
    Views: {
      [_ in never]: never;
    };
    Functions: {
      [_ in never]: never;
    };
    Enums: {
      [_ in never]: never;
    };
    CompositeTypes: {
      [_ in never]: never;
    };
  };
  api: {
    Tables: {
      [_ in never]: never;
    };
    Views: {
      [_ in never]: never;
    };
    Functions: {
      accept_rules: { Args: { p_rules_version: number }; Returns: Json };
      add_place: {
        Args: {
          p_category: string;
          p_lat: number;
          p_lng: number;
          p_name: string;
          p_not_same?: string[];
        };
        Returns: Json;
      };
      add_recovery_email: { Args: { p_email: string }; Returns: Json };
      answer_did_you_go: {
        Args: {
          p_place: string;
          p_price_bucket: string;
          p_verdict: string;
          p_went: boolean;
        };
        Returns: Json;
      };
      cancel_recovery_email_change: { Args: never; Returns: Json };
      comment: {
        Args: { p_client_id: string; p_post: string; p_text: string };
        Returns: Json;
      };
      confirm_recovery_email: { Args: { p_token: string }; Returns: Json };
      create_invite: { Args: never; Returns: Json };
      create_post: {
        Args: {
          p_acting_member: string;
          p_audience: string;
          p_client_id: string;
          p_delay_minutes: number;
          p_list: string;
          p_photos: Json;
          p_picks: string[];
          p_place: string;
          p_post_now: boolean;
          p_price_bucket: string;
          p_tags: string[];
          p_text: string;
          p_timer: string;
          p_verdict: string;
          p_visited_month: string;
        };
        Returns: Json;
      };
      create_profile: {
        Args: {
          p_account_type: string;
          p_display_name: string;
          p_dob: string;
          p_interests: string[];
          p_invite_code: string;
          p_rules_version: number;
          p_username: string;
        };
        Returns: Json;
      };
      delete_comment: { Args: { p_comment: string }; Returns: Json };
      find_same_place: {
        Args: { p_lat: number; p_lng: number; p_name: string };
        Returns: Json;
      };
      get_app_config: { Args: never; Returns: Json };
      get_follow_pins: {
        Args: {
          p_category: string;
          p_east: number;
          p_north: number;
          p_south: number;
          p_west: number;
        };
        Returns: Json;
      };
      get_following_feed: { Args: { p_cursor: string }; Returns: Json };
      get_near_feed: {
        Args: { p_cursor: string; p_lat: number; p_lng: number };
        Returns: Json;
      };
      get_notifications: { Args: { p_cursor: string }; Returns: Json };
      get_pins_tile: {
        Args: { p_category: string; p_x: number; p_y: number; p_z: number };
        Returns: Json;
      };
      get_place: { Args: { p_public_id: string }; Returns: Json };
      get_place_posts: {
        Args: { p_cursor: string; p_order: string; p_place: string };
        Returns: Json;
      };
      get_place_preview: { Args: { p_place: string }; Returns: Json };
      get_reactions: {
        Args: { p_cursor: string; p_post: string };
        Returns: Json;
      };
      get_saved: { Args: { p_cursor: string }; Returns: Json };
      get_settings: { Args: never; Returns: Json };
      get_weekend_strip: {
        Args: { p_lat: number; p_lng: number };
        Returns: Json;
      };
      like: { Args: { p_post: string }; Returns: Json };
      log_out_all_devices: { Args: never; Returns: Json };
      log_share_page_open: { Args: { p_has_app?: boolean }; Returns: undefined };
      log_ui_events: { Args: { p_events: Json }; Returns: Json };
      mark_been_here: {
        Args: { p_been: boolean; p_place: string };
        Returns: Json;
      };
      register_device: { Args: { p_install_id: string }; Returns: Json };
      register_push_token: { Args: { p_token: string }; Returns: Json };
      remove_push_token: { Args: { p_token: string }; Returns: Json };
      report: {
        Args: {
          p_note: string;
          p_reason: string;
          p_target_id: string;
          p_target_type: string;
        };
        Returns: Json;
      };
      request_photo_uploads: { Args: { p_count: number }; Returns: Json };
      save_place: { Args: { p_place: string }; Returns: Json };
      set_comments_off: {
        Args: { p_off: boolean; p_post: string };
        Returns: Json;
      };
      set_notification_prefs: { Args: { p_off: string[] }; Returns: Json };
      unlike: { Args: { p_post: string }; Returns: Json };
      unsave_place: { Args: { p_place: string }; Returns: Json };
      update_comment: {
        Args: { p_comment: string; p_text: string };
        Returns: Json;
      };
      update_profile: {
        Args: {
          p_bio: string;
          p_display_name: string;
          p_home_city: string;
          p_interests: string[];
          p_username: string;
        };
        Returns: Json;
      };
    };
    Enums: {
      [_ in never]: never;
    };
    CompositeTypes: {
      [_ in never]: never;
    };
  };
  app: {
    Tables: {
      abuse_signals: {
        Row: {
          kind: string;
          member_id: string;
          seen_at: string;
          value_hmac: string;
        };
        Insert: {
          kind: string;
          member_id: string;
          seen_at?: string;
          value_hmac: string;
        };
        Update: {
          kind?: string;
          member_id?: string;
          seen_at?: string;
          value_hmac?: string;
        };
        Relationships: [
          {
            foreignKeyName: 'abuse_signals_member_id_fkey';
            columns: ['member_id'];
            isOneToOne: false;
            referencedRelation: 'members';
            referencedColumns: ['id'];
          },
        ];
      };
      age_refusals: {
        Row: {
          identity_hmac: string;
          refused_until: string;
        };
        Insert: {
          identity_hmac: string;
          refused_until: string;
        };
        Update: {
          identity_hmac?: string;
          refused_until?: string;
        };
        Relationships: [];
      };
      app_config: {
        Row: {
          key: string;
          value: Json;
        };
        Insert: {
          key: string;
          value: Json;
        };
        Update: {
          key?: string;
          value?: Json;
        };
        Relationships: [];
      };
      areas: {
        Row: {
          id: string;
          name: string;
          polygon: unknown;
          synonyms: string[];
        };
        Insert: {
          id?: string;
          name: string;
          polygon: unknown;
          synonyms?: string[];
        };
        Update: {
          id?: string;
          name?: string;
          polygon?: unknown;
          synonyms?: string[];
        };
        Relationships: [];
      };
      audience_list_members: {
        Row: {
          created_at: string;
          list_id: string;
          member_id: string;
        };
        Insert: {
          created_at?: string;
          list_id: string;
          member_id: string;
        };
        Update: {
          created_at?: string;
          list_id?: string;
          member_id?: string;
        };
        Relationships: [
          {
            foreignKeyName: 'audience_list_members_list_id_fkey';
            columns: ['list_id'];
            isOneToOne: false;
            referencedRelation: 'audience_lists';
            referencedColumns: ['id'];
          },
          {
            foreignKeyName: 'audience_list_members_member_id_fkey';
            columns: ['member_id'];
            isOneToOne: false;
            referencedRelation: 'members';
            referencedColumns: ['id'];
          },
        ];
      };
      audience_lists: {
        Row: {
          created_at: string;
          id: string;
          name: string;
          owner_id: string;
        };
        Insert: {
          created_at?: string;
          id?: string;
          name: string;
          owner_id: string;
        };
        Update: {
          created_at?: string;
          id?: string;
          name?: string;
          owner_id?: string;
        };
        Relationships: [
          {
            foreignKeyName: 'audience_lists_owner_id_fkey';
            columns: ['owner_id'];
            isOneToOne: false;
            referencedRelation: 'members';
            referencedColumns: ['id'];
          },
        ];
      };
      audit_log: {
        Row: {
          action: string;
          at: string;
          id: number;
          reason: string | null;
          staff_id: string | null;
          target_ids: string[];
        };
        Insert: {
          action: string;
          at?: string;
          id?: never;
          reason?: string | null;
          staff_id?: string | null;
          target_ids?: string[];
        };
        Update: {
          action?: string;
          at?: string;
          id?: never;
          reason?: string | null;
          staff_id?: string | null;
          target_ids?: string[];
        };
        Relationships: [];
      };
      been_here: {
        Row: {
          created_at: string;
          member_id: string;
          place_id: string;
          source: string;
        };
        Insert: {
          created_at?: string;
          member_id: string;
          place_id: string;
          source: string;
        };
        Update: {
          created_at?: string;
          member_id?: string;
          place_id?: string;
          source?: string;
        };
        Relationships: [
          {
            foreignKeyName: 'been_here_member_id_fkey';
            columns: ['member_id'];
            isOneToOne: false;
            referencedRelation: 'members';
            referencedColumns: ['id'];
          },
          {
            foreignKeyName: 'been_here_place_id_fkey';
            columns: ['place_id'];
            isOneToOne: false;
            referencedRelation: 'places';
            referencedColumns: ['id'];
          },
        ];
      };
      beta_testers: {
        Row: {
          added_at: string;
          phone_hmac: string;
        };
        Insert: {
          added_at?: string;
          phone_hmac: string;
        };
        Update: {
          added_at?: string;
          phone_hmac?: string;
        };
        Relationships: [];
      };
      block_pairs: {
        Row: {
          a_id: string;
          b_id: string;
          blocker_id: string;
          created_at: string;
        };
        Insert: {
          a_id: string;
          b_id: string;
          blocker_id: string;
          created_at?: string;
        };
        Update: {
          a_id?: string;
          b_id?: string;
          blocker_id?: string;
          created_at?: string;
        };
        Relationships: [
          {
            foreignKeyName: 'block_pairs_a_id_fkey';
            columns: ['a_id'];
            isOneToOne: false;
            referencedRelation: 'members';
            referencedColumns: ['id'];
          },
          {
            foreignKeyName: 'block_pairs_b_id_fkey';
            columns: ['b_id'];
            isOneToOne: false;
            referencedRelation: 'members';
            referencedColumns: ['id'];
          },
          {
            foreignKeyName: 'block_pairs_mirror';
            columns: ['b_id', 'a_id', 'blocker_id'];
            isOneToOne: false;
            referencedRelation: 'block_pairs';
            referencedColumns: ['a_id', 'b_id', 'blocker_id'];
          },
        ];
      };
      categories: {
        Row: {
          chip: string;
          id: string;
          name: string;
          sort_order: number;
        };
        Insert: {
          chip: string;
          id: string;
          name: string;
          sort_order?: number;
        };
        Update: {
          chip?: string;
          id?: string;
          name?: string;
          sort_order?: number;
        };
        Relationships: [];
      };
      comments: {
        Row: {
          author_id: string;
          client_id: string | null;
          created_at: string;
          deleted_on: string | null;
          id: string;
          made_private: boolean;
          pending_text: string | null;
          post_id: string;
          status: string;
          text: string;
        };
        Insert: {
          author_id: string;
          client_id?: string | null;
          created_at?: string;
          deleted_on?: string | null;
          id?: string;
          made_private?: boolean;
          pending_text?: string | null;
          post_id: string;
          status?: string;
          text: string;
        };
        Update: {
          author_id?: string;
          client_id?: string | null;
          created_at?: string;
          deleted_on?: string | null;
          id?: string;
          made_private?: boolean;
          pending_text?: string | null;
          post_id?: string;
          status?: string;
          text?: string;
        };
        Relationships: [
          {
            foreignKeyName: 'comments_author_id_fkey';
            columns: ['author_id'];
            isOneToOne: false;
            referencedRelation: 'members';
            referencedColumns: ['id'];
          },
          {
            foreignKeyName: 'comments_post_id_fkey';
            columns: ['post_id'];
            isOneToOne: false;
            referencedRelation: 'posts';
            referencedColumns: ['id'];
          },
        ];
      };
      devices: {
        Row: {
          install_hash: string;
          member_id: string;
          registered_at: string;
          session_id: string;
        };
        Insert: {
          install_hash: string;
          member_id: string;
          registered_at?: string;
          session_id: string;
        };
        Update: {
          install_hash?: string;
          member_id?: string;
          registered_at?: string;
          session_id?: string;
        };
        Relationships: [];
      };
      email_jobs: {
        Row: {
          check_id: string | null;
          created_at: string;
          id: string;
          kind: string;
          member_id: string | null;
          request_id: string | null;
          sent_at: string | null;
          to_cipher: string | null;
        };
        Insert: {
          check_id?: string | null;
          created_at?: string;
          id?: string;
          kind: string;
          member_id?: string | null;
          request_id?: string | null;
          sent_at?: string | null;
          to_cipher?: string | null;
        };
        Update: {
          check_id?: string | null;
          created_at?: string;
          id?: string;
          kind?: string;
          member_id?: string | null;
          request_id?: string | null;
          sent_at?: string | null;
          to_cipher?: string | null;
        };
        Relationships: [
          {
            foreignKeyName: 'email_jobs_check_id_fkey';
            columns: ['check_id'];
            isOneToOne: false;
            referencedRelation: 'sign_in_email_checks';
            referencedColumns: ['id'];
          },
          {
            foreignKeyName: 'email_jobs_member_id_fkey';
            columns: ['member_id'];
            isOneToOne: false;
            referencedRelation: 'members';
            referencedColumns: ['id'];
          },
          {
            foreignKeyName: 'email_jobs_request_id_fkey';
            columns: ['request_id'];
            isOneToOne: false;
            referencedRelation: 'recovery_email_requests';
            referencedColumns: ['id'];
          },
        ];
      };
      feed_items: {
        Row: {
          author_id: string;
          day_rank: number;
          member_id: string;
          post_id: string;
          published_on: string;
        };
        Insert: {
          author_id: string;
          day_rank: number;
          member_id: string;
          post_id: string;
          published_on: string;
        };
        Update: {
          author_id?: string;
          day_rank?: number;
          member_id?: string;
          post_id?: string;
          published_on?: string;
        };
        Relationships: [
          {
            foreignKeyName: 'feed_items_member_id_fkey';
            columns: ['member_id'];
            isOneToOne: false;
            referencedRelation: 'members';
            referencedColumns: ['id'];
          },
          {
            foreignKeyName: 'feed_items_post_id_author_id_published_on_day_rank_fkey';
            columns: ['post_id', 'author_id', 'published_on', 'day_rank'];
            isOneToOne: false;
            referencedRelation: 'posts';
            referencedColumns: ['id', 'author_id', 'published_on', 'day_rank'];
          },
        ];
      };
      follow_requests: {
        Row: {
          created_at: string;
          requester_id: string;
          target_id: string;
        };
        Insert: {
          created_at?: string;
          requester_id: string;
          target_id: string;
        };
        Update: {
          created_at?: string;
          requester_id?: string;
          target_id?: string;
        };
        Relationships: [
          {
            foreignKeyName: 'follow_requests_requester_id_fkey';
            columns: ['requester_id'];
            isOneToOne: false;
            referencedRelation: 'members';
            referencedColumns: ['id'];
          },
          {
            foreignKeyName: 'follow_requests_target_id_fkey';
            columns: ['target_id'];
            isOneToOne: false;
            referencedRelation: 'members';
            referencedColumns: ['id'];
          },
        ];
      };
      follows: {
        Row: {
          created_at: string;
          followed_id: string;
          follower_id: string;
        };
        Insert: {
          created_at?: string;
          followed_id: string;
          follower_id: string;
        };
        Update: {
          created_at?: string;
          followed_id?: string;
          follower_id?: string;
        };
        Relationships: [
          {
            foreignKeyName: 'follows_followed_id_fkey';
            columns: ['followed_id'];
            isOneToOne: false;
            referencedRelation: 'members';
            referencedColumns: ['id'];
          },
          {
            foreignKeyName: 'follows_follower_id_fkey';
            columns: ['follower_id'];
            isOneToOne: false;
            referencedRelation: 'members';
            referencedColumns: ['id'];
          },
        ];
      };
      founder_alerts: {
        Row: {
          created_at: string;
          id: string;
          kind: string;
          queued: boolean;
          ref: string | null;
          sent_at: string | null;
        };
        Insert: {
          created_at?: string;
          id?: string;
          kind: string;
          queued?: boolean;
          ref?: string | null;
          sent_at?: string | null;
        };
        Update: {
          created_at?: string;
          id?: string;
          kind?: string;
          queued?: boolean;
          ref?: string | null;
          sent_at?: string | null;
        };
        Relationships: [];
      };
      invites: {
        Row: {
          code: string;
          created_at: string;
          expires_at: string;
          id: string;
          inviter_id: string | null;
          revoked: boolean;
          used_at: string | null;
          used_by: string | null;
        };
        Insert: {
          code: string;
          created_at?: string;
          expires_at: string;
          id?: string;
          inviter_id?: string | null;
          revoked?: boolean;
          used_at?: string | null;
          used_by?: string | null;
        };
        Update: {
          code?: string;
          created_at?: string;
          expires_at?: string;
          id?: string;
          inviter_id?: string | null;
          revoked?: boolean;
          used_at?: string | null;
          used_by?: string | null;
        };
        Relationships: [
          {
            foreignKeyName: 'invites_inviter_id_fkey';
            columns: ['inviter_id'];
            isOneToOne: false;
            referencedRelation: 'members';
            referencedColumns: ['id'];
          },
          {
            foreignKeyName: 'invites_used_by_fkey';
            columns: ['used_by'];
            isOneToOne: true;
            referencedRelation: 'members';
            referencedColumns: ['id'];
          },
        ];
      };
      known_installs: {
        Row: {
          first_seen_on: string;
          install_hash: string;
          last_seen_on: string;
          member_id: string;
        };
        Insert: {
          first_seen_on: string;
          install_hash: string;
          last_seen_on: string;
          member_id: string;
        };
        Update: {
          first_seen_on?: string;
          install_hash?: string;
          last_seen_on?: string;
          member_id?: string;
        };
        Relationships: [];
      };
      likes: {
        Row: {
          counts_in_public: boolean;
          made_private: boolean;
          member_id: string;
          post_id: string;
        };
        Insert: {
          counts_in_public?: boolean;
          made_private?: boolean;
          member_id: string;
          post_id: string;
        };
        Update: {
          counts_in_public?: boolean;
          made_private?: boolean;
          member_id?: string;
          post_id?: string;
        };
        Relationships: [
          {
            foreignKeyName: 'likes_member_id_fkey';
            columns: ['member_id'];
            isOneToOne: false;
            referencedRelation: 'members';
            referencedColumns: ['id'];
          },
          {
            foreignKeyName: 'likes_post_id_fkey';
            columns: ['post_id'];
            isOneToOne: false;
            referencedRelation: 'posts';
            referencedColumns: ['id'];
          },
        ];
      };
      member_private: {
        Row: {
          home_area_id: string | null;
          interests: string[];
          is_18_plus: boolean;
          legal_hold: boolean;
          member_id: string;
          posting_paused_until: string | null;
          rating_restricted_until: string | null;
          rules_version: number;
          strikes: number;
          time_zone: string;
        };
        Insert: {
          home_area_id?: string | null;
          interests?: string[];
          is_18_plus: boolean;
          legal_hold?: boolean;
          member_id: string;
          posting_paused_until?: string | null;
          rating_restricted_until?: string | null;
          rules_version: number;
          strikes?: number;
          time_zone?: string;
        };
        Update: {
          home_area_id?: string | null;
          interests?: string[];
          is_18_plus?: boolean;
          legal_hold?: boolean;
          member_id?: string;
          posting_paused_until?: string | null;
          rating_restricted_until?: string | null;
          rules_version?: number;
          strikes?: number;
          time_zone?: string;
        };
        Relationships: [
          {
            foreignKeyName: 'member_private_member_id_fkey';
            columns: ['member_id'];
            isOneToOne: true;
            referencedRelation: 'members';
            referencedColumns: ['id'];
          },
        ];
      };
      members: {
        Row: {
          bio: string | null;
          cohort: string;
          created_at: string;
          display_name: string | null;
          home_city: string | null;
          id: string;
          is_private: boolean;
          is_team: boolean;
          photo_id: string | null;
          status: string;
          username: string;
          username_changed_at: string | null;
        };
        Insert: {
          bio?: string | null;
          cohort?: string;
          created_at?: string;
          display_name?: string | null;
          home_city?: string | null;
          id: string;
          is_private?: boolean;
          is_team?: boolean;
          photo_id?: string | null;
          status?: string;
          username: string;
          username_changed_at?: string | null;
        };
        Update: {
          bio?: string | null;
          cohort?: string;
          created_at?: string;
          display_name?: string | null;
          home_city?: string | null;
          id?: string;
          is_private?: boolean;
          is_team?: boolean;
          photo_id?: string | null;
          status?: string;
          username?: string;
          username_changed_at?: string | null;
        };
        Relationships: [];
      };
      moderation_actions: {
        Row: {
          action: string;
          created_at: string;
          id: string;
          item_id: string;
          staff_id: string | null;
        };
        Insert: {
          action: string;
          created_at?: string;
          id?: string;
          item_id: string;
          staff_id?: string | null;
        };
        Update: {
          action?: string;
          created_at?: string;
          id?: string;
          item_id?: string;
          staff_id?: string | null;
        };
        Relationships: [
          {
            foreignKeyName: 'moderation_actions_item_id_fkey';
            columns: ['item_id'];
            isOneToOne: false;
            referencedRelation: 'moderation_items';
            referencedColumns: ['id'];
          },
        ];
      };
      moderation_items: {
        Row: {
          closed_at: string | null;
          created_at: string;
          due_at: string;
          id: string;
          kind: string;
          legal_hold: boolean;
          note: string | null;
          ref: string;
          safety: boolean;
          source: string;
          status: string;
        };
        Insert: {
          closed_at?: string | null;
          created_at?: string;
          due_at: string;
          id?: string;
          kind: string;
          legal_hold?: boolean;
          note?: string | null;
          ref: string;
          safety?: boolean;
          source: string;
          status?: string;
        };
        Update: {
          closed_at?: string | null;
          created_at?: string;
          due_at?: string;
          id?: string;
          kind?: string;
          legal_hold?: boolean;
          note?: string | null;
          ref?: string;
          safety?: boolean;
          source?: string;
          status?: string;
        };
        Relationships: [];
      };
      mutes: {
        Row: {
          created_at: string;
          member_id: string;
          muted_id: string;
        };
        Insert: {
          created_at?: string;
          member_id: string;
          muted_id: string;
        };
        Update: {
          created_at?: string;
          member_id?: string;
          muted_id?: string;
        };
        Relationships: [
          {
            foreignKeyName: 'mutes_member_id_fkey';
            columns: ['member_id'];
            isOneToOne: false;
            referencedRelation: 'members';
            referencedColumns: ['id'];
          },
          {
            foreignKeyName: 'mutes_muted_id_fkey';
            columns: ['muted_id'];
            isOneToOne: false;
            referencedRelation: 'members';
            referencedColumns: ['id'];
          },
        ];
      };
      notification_prefs: {
        Row: {
          member_id: string;
          off_types: string[];
        };
        Insert: {
          member_id: string;
          off_types?: string[];
        };
        Update: {
          member_id?: string;
          off_types?: string[];
        };
        Relationships: [
          {
            foreignKeyName: 'notification_prefs_member_id_fkey';
            columns: ['member_id'];
            isOneToOne: true;
            referencedRelation: 'members';
            referencedColumns: ['id'];
          },
        ];
      };
      notifications: {
        Row: {
          actor_id: string | null;
          created_at: string;
          id: string;
          member_id: string;
          ref: string | null;
          seen: boolean;
          type: string;
        };
        Insert: {
          actor_id?: string | null;
          created_at?: string;
          id?: string;
          member_id: string;
          ref?: string | null;
          seen?: boolean;
          type: string;
        };
        Update: {
          actor_id?: string | null;
          created_at?: string;
          id?: string;
          member_id?: string;
          ref?: string | null;
          seen?: boolean;
          type?: string;
        };
        Relationships: [
          {
            foreignKeyName: 'notifications_actor_id_fkey';
            columns: ['actor_id'];
            isOneToOne: false;
            referencedRelation: 'members';
            referencedColumns: ['id'];
          },
          {
            foreignKeyName: 'notifications_member_id_fkey';
            columns: ['member_id'];
            isOneToOne: false;
            referencedRelation: 'members';
            referencedColumns: ['id'];
          },
        ];
      };
      overture_category_map: {
        Row: {
          category_id: string;
          overture_category: string;
        };
        Insert: {
          category_id: string;
          overture_category: string;
        };
        Update: {
          category_id?: string;
          overture_category?: string;
        };
        Relationships: [
          {
            foreignKeyName: 'overture_category_map_category_id_fkey';
            columns: ['category_id'];
            isOneToOne: false;
            referencedRelation: 'categories';
            referencedColumns: ['id'];
          },
        ];
      };
      overture_licensed_sources: {
        Row: {
          licence: string;
          source: string;
        };
        Insert: {
          licence: string;
          source: string;
        };
        Update: {
          licence?: string;
          source?: string;
        };
        Relationships: [];
      };
      overture_links: {
        Row: {
          how: string;
          overture_id: string;
          place_id: string | null;
          release: string;
          sources: string[];
          updated_at: string;
        };
        Insert: {
          how: string;
          overture_id: string;
          place_id?: string | null;
          release: string;
          sources?: string[];
          updated_at?: string;
        };
        Update: {
          how?: string;
          overture_id?: string;
          place_id?: string | null;
          release?: string;
          sources?: string[];
          updated_at?: string;
        };
        Relationships: [
          {
            foreignKeyName: 'overture_links_place_id_fkey';
            columns: ['place_id'];
            isOneToOne: false;
            referencedRelation: 'places';
            referencedColumns: ['id'];
          },
        ];
      };
      overture_staging: {
        Row: {
          confidence: number;
          lat: number;
          lon: number;
          name: string;
          operating_status: string | null;
          overture_category: string;
          overture_id: string;
          sources: string[];
        };
        Insert: {
          confidence: number;
          lat: number;
          lon: number;
          name: string;
          operating_status?: string | null;
          overture_category: string;
          overture_id: string;
          sources?: string[];
        };
        Update: {
          confidence?: number;
          lat?: number;
          lon?: number;
          name?: string;
          operating_status?: string | null;
          overture_category?: string;
          overture_id?: string;
          sources?: string[];
        };
        Relationships: [];
      };
      photos: {
        Row: {
          created_at: string;
          id: string;
          owner_id: string;
          status: string;
        };
        Insert: {
          created_at?: string;
          id?: string;
          owner_id: string;
          status?: string;
        };
        Update: {
          created_at?: string;
          id?: string;
          owner_id?: string;
          status?: string;
        };
        Relationships: [
          {
            foreignKeyName: 'photos_owner_id_fkey';
            columns: ['owner_id'];
            isOneToOne: false;
            referencedRelation: 'members';
            referencedColumns: ['id'];
          },
        ];
      };
      place_import_reviews: {
        Row: {
          candidate_place_ids: string[];
          category_id: string | null;
          created_at: string;
          geom: unknown;
          id: number;
          name: string;
          overture_category: string;
          overture_id: string;
          reason: string;
          release: string;
          resolution: string | null;
          resolved_at: string | null;
          sources: string[];
        };
        Insert: {
          candidate_place_ids?: string[];
          category_id?: string | null;
          created_at?: string;
          geom: unknown;
          id?: never;
          name: string;
          overture_category: string;
          overture_id: string;
          reason: string;
          release: string;
          resolution?: string | null;
          resolved_at?: string | null;
          sources?: string[];
        };
        Update: {
          candidate_place_ids?: string[];
          category_id?: string | null;
          created_at?: string;
          geom?: unknown;
          id?: never;
          name?: string;
          overture_category?: string;
          overture_id?: string;
          reason?: string;
          release?: string;
          resolution?: string | null;
          resolved_at?: string | null;
          sources?: string[];
        };
        Relationships: [
          {
            foreignKeyName: 'place_import_reviews_category_id_fkey';
            columns: ['category_id'];
            isOneToOne: false;
            referencedRelation: 'categories';
            referencedColumns: ['id'];
          },
        ];
      };
      place_merges: {
        Row: {
          been_here: string[];
          been_here_dropped: Json;
          earlier_merges: string[];
          from_place: string;
          from_status: string;
          id: string;
          into_place: string;
          merged_at: string;
          overture_links: Json;
          posts: string[];
          purged_at: string | null;
          rating_times: Json;
          ratings: string[];
          ratings_superseded: string[];
          saves: string[];
          saves_dropped: Json;
          undone_at: string | null;
        };
        Insert: {
          been_here?: string[];
          been_here_dropped?: Json;
          earlier_merges?: string[];
          from_place: string;
          from_status: string;
          id?: string;
          into_place: string;
          merged_at?: string;
          overture_links?: Json;
          posts?: string[];
          purged_at?: string | null;
          rating_times?: Json;
          ratings?: string[];
          ratings_superseded?: string[];
          saves?: string[];
          saves_dropped?: Json;
          undone_at?: string | null;
        };
        Update: {
          been_here?: string[];
          been_here_dropped?: Json;
          earlier_merges?: string[];
          from_place?: string;
          from_status?: string;
          id?: string;
          into_place?: string;
          merged_at?: string;
          overture_links?: Json;
          posts?: string[];
          purged_at?: string | null;
          rating_times?: Json;
          ratings?: string[];
          ratings_superseded?: string[];
          saves?: string[];
          saves_dropped?: Json;
          undone_at?: string | null;
        };
        Relationships: [
          {
            foreignKeyName: 'place_merges_from_place_fkey';
            columns: ['from_place'];
            isOneToOne: false;
            referencedRelation: 'places';
            referencedColumns: ['id'];
          },
          {
            foreignKeyName: 'place_merges_into_place_fkey';
            columns: ['into_place'];
            isOneToOne: false;
            referencedRelation: 'places';
            referencedColumns: ['id'];
          },
        ];
      };
      place_stats: {
        Row: {
          eligible_public_post_count: number;
          place_id: string;
          price_givers: number;
          price_median: string | null;
          price_varies: boolean;
          public_pin: boolean;
          rater_weight: number;
          raters: number;
          score: number;
          top_tags: Json;
          worth_rate: number | null;
          worth_weighted: number;
        };
        Insert: {
          eligible_public_post_count?: number;
          place_id: string;
          price_givers?: number;
          price_median?: string | null;
          price_varies?: boolean;
          public_pin?: boolean;
          rater_weight?: number;
          raters?: number;
          score?: number;
          top_tags?: Json;
          worth_rate?: number | null;
          worth_weighted?: number;
        };
        Update: {
          eligible_public_post_count?: number;
          place_id?: string;
          price_givers?: number;
          price_median?: string | null;
          price_varies?: boolean;
          public_pin?: boolean;
          rater_weight?: number;
          raters?: number;
          score?: number;
          top_tags?: Json;
          worth_rate?: number | null;
          worth_weighted?: number;
        };
        Relationships: [
          {
            foreignKeyName: 'place_stats_place_id_fkey';
            columns: ['place_id'];
            isOneToOne: true;
            referencedRelation: 'places';
            referencedColumns: ['id'];
          },
        ];
      };
      places: {
        Row: {
          added_by: string | null;
          area_id: string | null;
          category_id: string;
          corrected_fields: string[];
          created_at: string;
          geom: unknown;
          id: string;
          merged_into: string | null;
          name: string | null;
          overture_id: string | null;
          public_id: string;
          rejected_at: string | null;
          source: string;
          status: string;
          updated_at: string;
        };
        Insert: {
          added_by?: string | null;
          area_id?: string | null;
          category_id: string;
          corrected_fields?: string[];
          created_at?: string;
          geom?: unknown;
          id?: string;
          merged_into?: string | null;
          name?: string | null;
          overture_id?: string | null;
          public_id?: string;
          rejected_at?: string | null;
          source: string;
          status?: string;
          updated_at?: string;
        };
        Update: {
          added_by?: string | null;
          area_id?: string | null;
          category_id?: string;
          corrected_fields?: string[];
          created_at?: string;
          geom?: unknown;
          id?: string;
          merged_into?: string | null;
          name?: string | null;
          overture_id?: string | null;
          public_id?: string;
          rejected_at?: string | null;
          source?: string;
          status?: string;
          updated_at?: string;
        };
        Relationships: [
          {
            foreignKeyName: 'places_added_by_fkey';
            columns: ['added_by'];
            isOneToOne: false;
            referencedRelation: 'members';
            referencedColumns: ['id'];
          },
          {
            foreignKeyName: 'places_area_id_fkey';
            columns: ['area_id'];
            isOneToOne: false;
            referencedRelation: 'areas';
            referencedColumns: ['id'];
          },
          {
            foreignKeyName: 'places_category_id_fkey';
            columns: ['category_id'];
            isOneToOne: false;
            referencedRelation: 'categories';
            referencedColumns: ['id'];
          },
          {
            foreignKeyName: 'places_merged_into_fkey';
            columns: ['merged_into'];
            isOneToOne: false;
            referencedRelation: 'places';
            referencedColumns: ['id'];
          },
        ];
      };
      post_audience: {
        Row: {
          member_id: string;
          post_id: string;
          source_list_id: string | null;
        };
        Insert: {
          member_id: string;
          post_id: string;
          source_list_id?: string | null;
        };
        Update: {
          member_id?: string;
          post_id?: string;
          source_list_id?: string | null;
        };
        Relationships: [
          {
            foreignKeyName: 'post_audience_member_id_fkey';
            columns: ['member_id'];
            isOneToOne: false;
            referencedRelation: 'members';
            referencedColumns: ['id'];
          },
          {
            foreignKeyName: 'post_audience_post_id_fkey';
            columns: ['post_id'];
            isOneToOne: false;
            referencedRelation: 'posts';
            referencedColumns: ['id'];
          },
          {
            foreignKeyName: 'post_audience_source_list_id_fkey';
            columns: ['source_list_id'];
            isOneToOne: false;
            referencedRelation: 'audience_lists';
            referencedColumns: ['id'];
          },
        ];
      };
      post_audience_pending: {
        Row: {
          member_id: string;
          post_id: string;
        };
        Insert: {
          member_id: string;
          post_id: string;
        };
        Update: {
          member_id?: string;
          post_id?: string;
        };
        Relationships: [
          {
            foreignKeyName: 'post_audience_pending_member_id_fkey';
            columns: ['member_id'];
            isOneToOne: false;
            referencedRelation: 'members';
            referencedColumns: ['id'];
          },
          {
            foreignKeyName: 'post_audience_pending_post_id_fkey';
            columns: ['post_id'];
            isOneToOne: false;
            referencedRelation: 'posts';
            referencedColumns: ['id'];
          },
        ];
      };
      post_photos: {
        Row: {
          location_result: string;
          photo_id: string;
          position: number;
          post_id: string;
        };
        Insert: {
          location_result: string;
          photo_id: string;
          position: number;
          post_id: string;
        };
        Update: {
          location_result?: string;
          photo_id?: string;
          position?: number;
          post_id?: string;
        };
        Relationships: [
          {
            foreignKeyName: 'post_photos_photo_id_fkey';
            columns: ['photo_id'];
            isOneToOne: true;
            referencedRelation: 'photos';
            referencedColumns: ['id'];
          },
          {
            foreignKeyName: 'post_photos_post_id_fkey';
            columns: ['post_id'];
            isOneToOne: false;
            referencedRelation: 'posts';
            referencedColumns: ['id'];
          },
        ];
      };
      post_picks: {
        Row: {
          member_id: string;
          post_id: string;
        };
        Insert: {
          member_id: string;
          post_id: string;
        };
        Update: {
          member_id?: string;
          post_id?: string;
        };
        Relationships: [
          {
            foreignKeyName: 'post_picks_member_id_fkey';
            columns: ['member_id'];
            isOneToOne: false;
            referencedRelation: 'members';
            referencedColumns: ['id'];
          },
          {
            foreignKeyName: 'post_picks_post_id_fkey';
            columns: ['post_id'];
            isOneToOne: false;
            referencedRelation: 'posts';
            referencedColumns: ['id'];
          },
        ];
      };
      post_rank: {
        Row: {
          like_weight: number;
          post_id: string;
          score: number;
        };
        Insert: {
          like_weight?: number;
          post_id: string;
          score?: number;
        };
        Update: {
          like_weight?: number;
          post_id?: string;
          score?: number;
        };
        Relationships: [
          {
            foreignKeyName: 'post_rank_post_id_fkey';
            columns: ['post_id'];
            isOneToOne: true;
            referencedRelation: 'posts';
            referencedColumns: ['id'];
          },
        ];
      };
      posts: {
        Row: {
          audience: string;
          author_id: string;
          client_id: string;
          comments_off: boolean;
          created_at: string;
          day_rank: number | null;
          deleted_on: string | null;
          held_reason: string | null;
          id: string;
          list_id: string | null;
          pending_at: string | null;
          pending_audience: string | null;
          pending_list_id: string | null;
          pending_text: string | null;
          place_id: string;
          publish_at: string;
          published_on: string | null;
          status: string;
          tags: string[];
          text: string | null;
          visited_month: string | null;
        };
        Insert: {
          audience: string;
          author_id: string;
          client_id: string;
          comments_off?: boolean;
          created_at?: string;
          day_rank?: number | null;
          deleted_on?: string | null;
          held_reason?: string | null;
          id?: string;
          list_id?: string | null;
          pending_at?: string | null;
          pending_audience?: string | null;
          pending_list_id?: string | null;
          pending_text?: string | null;
          place_id: string;
          publish_at: string;
          published_on?: string | null;
          status?: string;
          tags?: string[];
          text?: string | null;
          visited_month?: string | null;
        };
        Update: {
          audience?: string;
          author_id?: string;
          client_id?: string;
          comments_off?: boolean;
          created_at?: string;
          day_rank?: number | null;
          deleted_on?: string | null;
          held_reason?: string | null;
          id?: string;
          list_id?: string | null;
          pending_at?: string | null;
          pending_audience?: string | null;
          pending_list_id?: string | null;
          pending_text?: string | null;
          place_id?: string;
          publish_at?: string;
          published_on?: string | null;
          status?: string;
          tags?: string[];
          text?: string | null;
          visited_month?: string | null;
        };
        Relationships: [
          {
            foreignKeyName: 'posts_author_id_fkey';
            columns: ['author_id'];
            isOneToOne: false;
            referencedRelation: 'members';
            referencedColumns: ['id'];
          },
          {
            foreignKeyName: 'posts_list_id_fkey';
            columns: ['list_id'];
            isOneToOne: false;
            referencedRelation: 'audience_lists';
            referencedColumns: ['id'];
          },
          {
            foreignKeyName: 'posts_pending_list_id_fkey';
            columns: ['pending_list_id'];
            isOneToOne: false;
            referencedRelation: 'audience_lists';
            referencedColumns: ['id'];
          },
          {
            foreignKeyName: 'posts_place_id_fkey';
            columns: ['place_id'];
            isOneToOne: false;
            referencedRelation: 'places';
            referencedColumns: ['id'];
          },
        ];
      };
      push_tokens: {
        Row: {
          id: string;
          last_seen_at: string;
          member_id: string;
          token: string;
        };
        Insert: {
          id?: string;
          last_seen_at?: string;
          member_id: string;
          token: string;
        };
        Update: {
          id?: string;
          last_seen_at?: string;
          member_id?: string;
          token?: string;
        };
        Relationships: [
          {
            foreignKeyName: 'push_tokens_member_id_fkey';
            columns: ['member_id'];
            isOneToOne: false;
            referencedRelation: 'members';
            referencedColumns: ['id'];
          },
        ];
      };
      rate_buckets: {
        Row: {
          action: string;
          count: number;
          key: string;
          window_start: string;
        };
        Insert: {
          action: string;
          count: number;
          key: string;
          window_start: string;
        };
        Update: {
          action?: string;
          count?: number;
          key?: string;
          window_start?: string;
        };
        Relationships: [
          {
            foreignKeyName: 'rate_buckets_action_fkey';
            columns: ['action'];
            isOneToOne: false;
            referencedRelation: 'rate_limits';
            referencedColumns: ['action'];
          },
        ];
      };
      rate_limits: {
        Row: {
          action: string;
          max_count: number;
          window_seconds: number;
        };
        Insert: {
          action: string;
          max_count: number;
          window_seconds: number;
        };
        Update: {
          action?: string;
          max_count?: number;
          window_seconds?: number;
        };
        Relationships: [];
      };
      rating_flags: {
        Row: {
          flagged_at: string;
          item_id: string;
          rating_id: string;
          reasons: string[];
        };
        Insert: {
          flagged_at?: string;
          item_id: string;
          rating_id: string;
          reasons: string[];
        };
        Update: {
          flagged_at?: string;
          item_id?: string;
          rating_id?: string;
          reasons?: string[];
        };
        Relationships: [
          {
            foreignKeyName: 'rating_flags_item_id_fkey';
            columns: ['item_id'];
            isOneToOne: false;
            referencedRelation: 'moderation_items';
            referencedColumns: ['id'];
          },
          {
            foreignKeyName: 'rating_flags_rating_id_fkey';
            columns: ['rating_id'];
            isOneToOne: true;
            referencedRelation: 'ratings';
            referencedColumns: ['id'];
          },
        ];
      };
      ratings: {
        Row: {
          active_from: string | null;
          created_at: string;
          id: string;
          member_id: string;
          place_id: string;
          price_bucket: string | null;
          source: string;
          source_id: string;
          status: string;
          verdict: string;
        };
        Insert: {
          active_from?: string | null;
          created_at?: string;
          id?: string;
          member_id: string;
          place_id: string;
          price_bucket?: string | null;
          source: string;
          source_id: string;
          status?: string;
          verdict: string;
        };
        Update: {
          active_from?: string | null;
          created_at?: string;
          id?: string;
          member_id?: string;
          place_id?: string;
          price_bucket?: string | null;
          source?: string;
          source_id?: string;
          status?: string;
          verdict?: string;
        };
        Relationships: [
          {
            foreignKeyName: 'ratings_member_id_fkey';
            columns: ['member_id'];
            isOneToOne: false;
            referencedRelation: 'members';
            referencedColumns: ['id'];
          },
          {
            foreignKeyName: 'ratings_place_id_fkey';
            columns: ['place_id'];
            isOneToOne: false;
            referencedRelation: 'places';
            referencedColumns: ['id'];
          },
        ];
      };
      recovery_email_requests: {
        Row: {
          created_at: string;
          email_cipher: string;
          email_hmac: string;
          expires_at: string;
          id: string;
          member_id: string;
          token_hash: string | null;
          used_at: string | null;
        };
        Insert: {
          created_at?: string;
          email_cipher: string;
          email_hmac: string;
          expires_at?: string;
          id?: string;
          member_id: string;
          token_hash?: string | null;
          used_at?: string | null;
        };
        Update: {
          created_at?: string;
          email_cipher?: string;
          email_hmac?: string;
          expires_at?: string;
          id?: string;
          member_id?: string;
          token_hash?: string | null;
          used_at?: string | null;
        };
        Relationships: [
          {
            foreignKeyName: 'recovery_email_requests_member_id_fkey';
            columns: ['member_id'];
            isOneToOne: false;
            referencedRelation: 'members';
            referencedColumns: ['id'];
          },
        ];
      };
      recovery_emails: {
        Row: {
          change_after: string | null;
          change_id: string | null;
          email_cipher: string | null;
          email_hmac: string | null;
          member_id: string;
          pending_cipher: string | null;
          pending_hmac: string | null;
          verified_on: string | null;
        };
        Insert: {
          change_after?: string | null;
          change_id?: string | null;
          email_cipher?: string | null;
          email_hmac?: string | null;
          member_id: string;
          pending_cipher?: string | null;
          pending_hmac?: string | null;
          verified_on?: string | null;
        };
        Update: {
          change_after?: string | null;
          change_id?: string | null;
          email_cipher?: string | null;
          email_hmac?: string | null;
          member_id?: string;
          pending_cipher?: string | null;
          pending_hmac?: string | null;
          verified_on?: string | null;
        };
        Relationships: [
          {
            foreignKeyName: 'recovery_emails_member_id_fkey';
            columns: ['member_id'];
            isOneToOne: true;
            referencedRelation: 'members';
            referencedColumns: ['id'];
          },
        ];
      };
      report_reasons: {
        Row: {
          category: string;
          reason: string;
          targets: string[];
        };
        Insert: {
          category: string;
          reason: string;
          targets: string[];
        };
        Update: {
          category?: string;
          reason?: string;
          targets?: string[];
        };
        Relationships: [];
      };
      reports: {
        Row: {
          created_at: string;
          established: boolean;
          hide_post_id: string | null;
          id: string;
          item_id: string;
          note: string | null;
          reason: string;
          reporter_id: string | null;
        };
        Insert: {
          created_at?: string;
          established: boolean;
          hide_post_id?: string | null;
          id?: string;
          item_id: string;
          note?: string | null;
          reason: string;
          reporter_id?: string | null;
        };
        Update: {
          created_at?: string;
          established?: boolean;
          hide_post_id?: string | null;
          id?: string;
          item_id?: string;
          note?: string | null;
          reason?: string;
          reporter_id?: string | null;
        };
        Relationships: [
          {
            foreignKeyName: 'reports_item_id_fkey';
            columns: ['item_id'];
            isOneToOne: false;
            referencedRelation: 'moderation_items';
            referencedColumns: ['id'];
          },
          {
            foreignKeyName: 'reports_reason_fkey';
            columns: ['reason'];
            isOneToOne: false;
            referencedRelation: 'report_reasons';
            referencedColumns: ['reason'];
          },
          {
            foreignKeyName: 'reports_reporter_id_fkey';
            columns: ['reporter_id'];
            isOneToOne: false;
            referencedRelation: 'members';
            referencedColumns: ['id'];
          },
        ];
      };
      reserved_usernames: {
        Row: {
          match: string;
          term: string;
        };
        Insert: {
          match?: string;
          term: string;
        };
        Update: {
          match?: string;
          term?: string;
        };
        Relationships: [];
      };
      review_kinds: {
        Row: {
          due_hours: number;
          kind: string;
        };
        Insert: {
          due_hours: number;
          kind: string;
        };
        Update: {
          due_hours?: number;
          kind?: string;
        };
        Relationships: [];
      };
      revocation_export_state: {
        Row: {
          last_xact: unknown;
          singleton: boolean;
          updated_at: string;
        };
        Insert: {
          last_xact?: unknown;
          singleton?: boolean;
          updated_at?: string;
        };
        Update: {
          last_xact?: unknown;
          singleton?: boolean;
          updated_at?: string;
        };
        Relationships: [];
      };
      revocation_log: {
        Row: {
          at: string;
          id: number;
          ids: string[];
          kind: string;
          new_value: string | null;
          xact: unknown;
        };
        Insert: {
          at?: string;
          id?: never;
          ids: string[];
          kind: string;
          new_value?: string | null;
          xact?: unknown;
        };
        Update: {
          at?: string;
          id?: never;
          ids?: string[];
          kind?: string;
          new_value?: string | null;
          xact?: unknown;
        };
        Relationships: [];
      };
      risky_terms: {
        Row: {
          added_on: string;
          term: string;
        };
        Insert: {
          added_on?: string;
          term: string;
        };
        Update: {
          added_on?: string;
          term?: string;
        };
        Relationships: [];
      };
      saves: {
        Row: {
          answered_on: string | null;
          asked_on: string | null;
          created_at: string;
          id: string;
          member_id: string;
          place_id: string;
        };
        Insert: {
          answered_on?: string | null;
          asked_on?: string | null;
          created_at?: string;
          id?: string;
          member_id: string;
          place_id: string;
        };
        Update: {
          answered_on?: string | null;
          asked_on?: string | null;
          created_at?: string;
          id?: string;
          member_id?: string;
          place_id?: string;
        };
        Relationships: [
          {
            foreignKeyName: 'saves_member_id_fkey';
            columns: ['member_id'];
            isOneToOne: false;
            referencedRelation: 'members';
            referencedColumns: ['id'];
          },
          {
            foreignKeyName: 'saves_place_id_fkey';
            columns: ['place_id'];
            isOneToOne: false;
            referencedRelation: 'places';
            referencedColumns: ['id'];
          },
        ];
      };
      search_terms: {
        Row: {
          kind: string;
          term: string;
          value: string;
        };
        Insert: {
          kind: string;
          term: string;
          value: string;
        };
        Update: {
          kind?: string;
          term?: string;
          value?: string;
        };
        Relationships: [];
      };
      sign_in_email_checks: {
        Row: {
          code_hash: string | null;
          created_at: string;
          expires_at: string;
          id: string;
          install_hash: string;
          member_id: string;
          tries: number;
          verified_at: string | null;
        };
        Insert: {
          code_hash?: string | null;
          created_at?: string;
          expires_at?: string;
          id?: string;
          install_hash: string;
          member_id: string;
          tries?: number;
          verified_at?: string | null;
        };
        Update: {
          code_hash?: string | null;
          created_at?: string;
          expires_at?: string;
          id?: string;
          install_hash?: string;
          member_id?: string;
          tries?: number;
          verified_at?: string | null;
        };
        Relationships: [
          {
            foreignKeyName: 'sign_in_email_checks_member_id_fkey';
            columns: ['member_id'];
            isOneToOne: false;
            referencedRelation: 'members';
            referencedColumns: ['id'];
          },
        ];
      };
      staff: {
        Row: {
          added_at: string;
          login_id: string;
          role: string;
          totp_factor_id: string;
        };
        Insert: {
          added_at?: string;
          login_id: string;
          role: string;
          totp_factor_id: string;
        };
        Update: {
          added_at?: string;
          login_id?: string;
          role?: string;
          totp_factor_id?: string;
        };
        Relationships: [];
      };
    };
    Views: {
      [_ in never]: never;
    };
    Functions: {
      [_ in never]: never;
    };
    Enums: {
      [_ in never]: never;
    };
    CompositeTypes: {
      [_ in never]: never;
    };
  };
  extensions: {
    Tables: {
      spatial_ref_sys: {
        Row: {
          auth_name: string | null;
          auth_srid: number | null;
          proj4text: string | null;
          srid: number;
          srtext: string | null;
        };
        Insert: {
          auth_name?: string | null;
          auth_srid?: number | null;
          proj4text?: string | null;
          srid: number;
          srtext?: string | null;
        };
        Update: {
          auth_name?: string | null;
          auth_srid?: number | null;
          proj4text?: string | null;
          srid?: number;
          srtext?: string | null;
        };
        Relationships: [];
      };
    };
    Views: {
      geography_columns: {
        Row: {
          coord_dimension: number | null;
          f_geography_column: unknown;
          f_table_catalog: unknown;
          f_table_name: unknown;
          f_table_schema: unknown;
          srid: number | null;
          type: string | null;
        };
        Relationships: [];
      };
      geometry_columns: {
        Row: {
          coord_dimension: number | null;
          f_geometry_column: unknown;
          f_table_catalog: string | null;
          f_table_name: unknown;
          f_table_schema: unknown;
          srid: number | null;
          type: string | null;
        };
        Insert: {
          coord_dimension?: number | null;
          f_geometry_column?: unknown;
          f_table_catalog?: string | null;
          f_table_name?: unknown;
          f_table_schema?: unknown;
          srid?: number | null;
          type?: string | null;
        };
        Update: {
          coord_dimension?: number | null;
          f_geometry_column?: unknown;
          f_table_catalog?: string | null;
          f_table_name?: unknown;
          f_table_schema?: unknown;
          srid?: number | null;
          type?: string | null;
        };
        Relationships: [];
      };
      pg_stat_statements: {
        Row: {
          calls: number | null;
          dbid: unknown;
          jit_deform_count: number | null;
          jit_deform_time: number | null;
          jit_emission_count: number | null;
          jit_emission_time: number | null;
          jit_functions: number | null;
          jit_generation_time: number | null;
          jit_inlining_count: number | null;
          jit_inlining_time: number | null;
          jit_optimization_count: number | null;
          jit_optimization_time: number | null;
          local_blk_read_time: number | null;
          local_blk_write_time: number | null;
          local_blks_dirtied: number | null;
          local_blks_hit: number | null;
          local_blks_read: number | null;
          local_blks_written: number | null;
          max_exec_time: number | null;
          max_plan_time: number | null;
          mean_exec_time: number | null;
          mean_plan_time: number | null;
          min_exec_time: number | null;
          min_plan_time: number | null;
          minmax_stats_since: string | null;
          plans: number | null;
          query: string | null;
          queryid: number | null;
          rows: number | null;
          shared_blk_read_time: number | null;
          shared_blk_write_time: number | null;
          shared_blks_dirtied: number | null;
          shared_blks_hit: number | null;
          shared_blks_read: number | null;
          shared_blks_written: number | null;
          stats_since: string | null;
          stddev_exec_time: number | null;
          stddev_plan_time: number | null;
          temp_blk_read_time: number | null;
          temp_blk_write_time: number | null;
          temp_blks_read: number | null;
          temp_blks_written: number | null;
          toplevel: boolean | null;
          total_exec_time: number | null;
          total_plan_time: number | null;
          userid: unknown;
          wal_bytes: number | null;
          wal_fpi: number | null;
          wal_records: number | null;
        };
        Relationships: [];
      };
      pg_stat_statements_info: {
        Row: {
          dealloc: number | null;
          stats_reset: string | null;
        };
        Relationships: [];
      };
    };
    Functions: {
      _postgis_deprecate: {
        Args: { newname: string; oldname: string; version: string };
        Returns: undefined;
      };
      _postgis_index_extent: {
        Args: { col: string; tbl: unknown };
        Returns: unknown;
      };
      _postgis_pgsql_version: { Args: never; Returns: string };
      _postgis_scripts_pgsql_version: { Args: never; Returns: string };
      _postgis_selectivity: {
        Args: { att_name: string; geom: unknown; mode?: string; tbl: unknown };
        Returns: number;
      };
      _postgis_stats: {
        Args: { ''?: string; att_name: string; tbl: unknown };
        Returns: string;
      };
      _st_3dintersects: {
        Args: { geom1: unknown; geom2: unknown };
        Returns: boolean;
      };
      _st_contains: {
        Args: { geom1: unknown; geom2: unknown };
        Returns: boolean;
      };
      _st_containsproperly: {
        Args: { geom1: unknown; geom2: unknown };
        Returns: boolean;
      };
      _st_coveredby:
        | { Args: { geog1: unknown; geog2: unknown }; Returns: boolean }
        | { Args: { geom1: unknown; geom2: unknown }; Returns: boolean };
      _st_covers:
        | { Args: { geog1: unknown; geog2: unknown }; Returns: boolean }
        | { Args: { geom1: unknown; geom2: unknown }; Returns: boolean };
      _st_crosses: {
        Args: { geom1: unknown; geom2: unknown };
        Returns: boolean;
      };
      _st_dwithin: {
        Args: {
          geog1: unknown;
          geog2: unknown;
          tolerance: number;
          use_spheroid?: boolean;
        };
        Returns: boolean;
      };
      _st_equals: { Args: { geom1: unknown; geom2: unknown }; Returns: boolean };
      _st_intersects: {
        Args: { geom1: unknown; geom2: unknown };
        Returns: boolean;
      };
      _st_linecrossingdirection: {
        Args: { line1: unknown; line2: unknown };
        Returns: number;
      };
      _st_longestline: {
        Args: { geom1: unknown; geom2: unknown };
        Returns: unknown;
      };
      _st_maxdistance: {
        Args: { geom1: unknown; geom2: unknown };
        Returns: number;
      };
      _st_orderingequals: {
        Args: { geom1: unknown; geom2: unknown };
        Returns: boolean;
      };
      _st_overlaps: {
        Args: { geom1: unknown; geom2: unknown };
        Returns: boolean;
      };
      _st_sortablehash: { Args: { geom: unknown }; Returns: number };
      _st_touches: {
        Args: { geom1: unknown; geom2: unknown };
        Returns: boolean;
      };
      _st_voronoi: {
        Args: {
          clip?: unknown;
          g1: unknown;
          return_polygons?: boolean;
          tolerance?: number;
        };
        Returns: unknown;
      };
      _st_within: { Args: { geom1: unknown; geom2: unknown }; Returns: boolean };
      addauth: { Args: { '': string }; Returns: boolean };
      addgeometrycolumn:
        | {
            Args: {
              catalog_name: string;
              column_name: string;
              new_dim: number;
              new_srid_in: number;
              new_type: string;
              schema_name: string;
              table_name: string;
              use_typmod?: boolean;
            };
            Returns: string;
          }
        | {
            Args: {
              column_name: string;
              new_dim: number;
              new_srid: number;
              new_type: string;
              schema_name: string;
              table_name: string;
              use_typmod?: boolean;
            };
            Returns: string;
          }
        | {
            Args: {
              column_name: string;
              new_dim: number;
              new_srid: number;
              new_type: string;
              table_name: string;
              use_typmod?: boolean;
            };
            Returns: string;
          };
      dearmor: { Args: { '': string }; Returns: string };
      disablelongtransactions: { Args: never; Returns: string };
      dropgeometrycolumn:
        | {
            Args: {
              catalog_name: string;
              column_name: string;
              schema_name: string;
              table_name: string;
            };
            Returns: string;
          }
        | {
            Args: {
              column_name: string;
              schema_name: string;
              table_name: string;
            };
            Returns: string;
          }
        | { Args: { column_name: string; table_name: string }; Returns: string };
      dropgeometrytable:
        | {
            Args: {
              catalog_name: string;
              schema_name: string;
              table_name: string;
            };
            Returns: string;
          }
        | { Args: { schema_name: string; table_name: string }; Returns: string }
        | { Args: { table_name: string }; Returns: string };
      enablelongtransactions: { Args: never; Returns: string };
      equals: { Args: { geom1: unknown; geom2: unknown }; Returns: boolean };
      gen_random_uuid: { Args: never; Returns: string };
      gen_salt: { Args: { '': string }; Returns: string };
      geometry: { Args: { '': string }; Returns: unknown };
      geometry_above: {
        Args: { geom1: unknown; geom2: unknown };
        Returns: boolean;
      };
      geometry_below: {
        Args: { geom1: unknown; geom2: unknown };
        Returns: boolean;
      };
      geometry_cmp: {
        Args: { geom1: unknown; geom2: unknown };
        Returns: number;
      };
      geometry_contained_3d: {
        Args: { geom1: unknown; geom2: unknown };
        Returns: boolean;
      };
      geometry_contains: {
        Args: { geom1: unknown; geom2: unknown };
        Returns: boolean;
      };
      geometry_contains_3d: {
        Args: { geom1: unknown; geom2: unknown };
        Returns: boolean;
      };
      geometry_distance_box: {
        Args: { geom1: unknown; geom2: unknown };
        Returns: number;
      };
      geometry_distance_centroid: {
        Args: { geom1: unknown; geom2: unknown };
        Returns: number;
      };
      geometry_eq: {
        Args: { geom1: unknown; geom2: unknown };
        Returns: boolean;
      };
      geometry_ge: {
        Args: { geom1: unknown; geom2: unknown };
        Returns: boolean;
      };
      geometry_gt: {
        Args: { geom1: unknown; geom2: unknown };
        Returns: boolean;
      };
      geometry_le: {
        Args: { geom1: unknown; geom2: unknown };
        Returns: boolean;
      };
      geometry_left: {
        Args: { geom1: unknown; geom2: unknown };
        Returns: boolean;
      };
      geometry_lt: {
        Args: { geom1: unknown; geom2: unknown };
        Returns: boolean;
      };
      geometry_overabove: {
        Args: { geom1: unknown; geom2: unknown };
        Returns: boolean;
      };
      geometry_overbelow: {
        Args: { geom1: unknown; geom2: unknown };
        Returns: boolean;
      };
      geometry_overlaps: {
        Args: { geom1: unknown; geom2: unknown };
        Returns: boolean;
      };
      geometry_overlaps_3d: {
        Args: { geom1: unknown; geom2: unknown };
        Returns: boolean;
      };
      geometry_overleft: {
        Args: { geom1: unknown; geom2: unknown };
        Returns: boolean;
      };
      geometry_overright: {
        Args: { geom1: unknown; geom2: unknown };
        Returns: boolean;
      };
      geometry_right: {
        Args: { geom1: unknown; geom2: unknown };
        Returns: boolean;
      };
      geometry_same: {
        Args: { geom1: unknown; geom2: unknown };
        Returns: boolean;
      };
      geometry_same_3d: {
        Args: { geom1: unknown; geom2: unknown };
        Returns: boolean;
      };
      geometry_within: {
        Args: { geom1: unknown; geom2: unknown };
        Returns: boolean;
      };
      geomfromewkt: { Args: { '': string }; Returns: unknown };
      gettransactionid: { Args: never; Returns: unknown };
      longtransactionsenabled: { Args: never; Returns: boolean };
      pg_stat_statements: {
        Args: { showtext: boolean };
        Returns: Record<string, unknown>[];
      };
      pg_stat_statements_info: { Args: never; Returns: Record<string, unknown> };
      pg_stat_statements_reset: {
        Args: {
          dbid?: unknown;
          minmax_only?: boolean;
          queryid?: number;
          userid?: unknown;
        };
        Returns: string;
      };
      pgp_armor_headers: {
        Args: { '': string };
        Returns: Record<string, unknown>[];
      };
      populate_geometry_columns:
        | { Args: { tbl_oid: unknown; use_typmod?: boolean }; Returns: number }
        | { Args: { use_typmod?: boolean }; Returns: string };
      postgis_constraint_dims: {
        Args: { geomcolumn: string; geomschema: string; geomtable: string };
        Returns: number;
      };
      postgis_constraint_srid: {
        Args: { geomcolumn: string; geomschema: string; geomtable: string };
        Returns: number;
      };
      postgis_constraint_type: {
        Args: { geomcolumn: string; geomschema: string; geomtable: string };
        Returns: string;
      };
      postgis_extensions_upgrade: { Args: never; Returns: string };
      postgis_full_version: { Args: never; Returns: string };
      postgis_geos_version: { Args: never; Returns: string };
      postgis_lib_build_date: { Args: never; Returns: string };
      postgis_lib_revision: { Args: never; Returns: string };
      postgis_lib_version: { Args: never; Returns: string };
      postgis_libjson_version: { Args: never; Returns: string };
      postgis_liblwgeom_version: { Args: never; Returns: string };
      postgis_libprotobuf_version: { Args: never; Returns: string };
      postgis_libxml_version: { Args: never; Returns: string };
      postgis_proj_version: { Args: never; Returns: string };
      postgis_scripts_build_date: { Args: never; Returns: string };
      postgis_scripts_installed: { Args: never; Returns: string };
      postgis_scripts_released: { Args: never; Returns: string };
      postgis_svn_version: { Args: never; Returns: string };
      postgis_type_name: {
        Args: {
          coord_dimension: number;
          geomname: string;
          use_new_name?: boolean;
        };
        Returns: string;
      };
      postgis_version: { Args: never; Returns: string };
      postgis_wagyu_version: { Args: never; Returns: string };
      show_limit: { Args: never; Returns: number };
      show_trgm: { Args: { '': string }; Returns: string[] };
      st_3dclosestpoint: {
        Args: { geom1: unknown; geom2: unknown };
        Returns: unknown;
      };
      st_3ddistance: {
        Args: { geom1: unknown; geom2: unknown };
        Returns: number;
      };
      st_3dintersects: {
        Args: { geom1: unknown; geom2: unknown };
        Returns: boolean;
      };
      st_3dlongestline: {
        Args: { geom1: unknown; geom2: unknown };
        Returns: unknown;
      };
      st_3dmakebox: {
        Args: { geom1: unknown; geom2: unknown };
        Returns: unknown;
      };
      st_3dmaxdistance: {
        Args: { geom1: unknown; geom2: unknown };
        Returns: number;
      };
      st_3dshortestline: {
        Args: { geom1: unknown; geom2: unknown };
        Returns: unknown;
      };
      st_addpoint: {
        Args: { geom1: unknown; geom2: unknown };
        Returns: unknown;
      };
      st_angle:
        | { Args: { line1: unknown; line2: unknown }; Returns: number }
        | {
            Args: { pt1: unknown; pt2: unknown; pt3: unknown; pt4?: unknown };
            Returns: number;
          };
      st_area:
        | { Args: { geog: unknown; use_spheroid?: boolean }; Returns: number }
        | { Args: { '': string }; Returns: number };
      st_asencodedpolyline: {
        Args: { geom: unknown; nprecision?: number };
        Returns: string;
      };
      st_asewkt: { Args: { '': string }; Returns: string };
      st_asgeojson:
        | {
            Args: { geog: unknown; maxdecimaldigits?: number; options?: number };
            Returns: string;
          }
        | {
            Args: { geom: unknown; maxdecimaldigits?: number; options?: number };
            Returns: string;
          }
        | {
            Args: {
              geom_column?: string;
              maxdecimaldigits?: number;
              pretty_bool?: boolean;
              r: Record<string, unknown>;
            };
            Returns: string;
          }
        | { Args: { '': string }; Returns: string };
      st_asgml:
        | {
            Args: {
              geog: unknown;
              id?: string;
              maxdecimaldigits?: number;
              nprefix?: string;
              options?: number;
            };
            Returns: string;
          }
        | {
            Args: { geom: unknown; maxdecimaldigits?: number; options?: number };
            Returns: string;
          }
        | { Args: { '': string }; Returns: string }
        | {
            Args: {
              geog: unknown;
              id?: string;
              maxdecimaldigits?: number;
              nprefix?: string;
              options?: number;
              version: number;
            };
            Returns: string;
          }
        | {
            Args: {
              geom: unknown;
              id?: string;
              maxdecimaldigits?: number;
              nprefix?: string;
              options?: number;
              version: number;
            };
            Returns: string;
          };
      st_askml:
        | {
            Args: { geog: unknown; maxdecimaldigits?: number; nprefix?: string };
            Returns: string;
          }
        | {
            Args: { geom: unknown; maxdecimaldigits?: number; nprefix?: string };
            Returns: string;
          }
        | { Args: { '': string }; Returns: string };
      st_aslatlontext: {
        Args: { geom: unknown; tmpl?: string };
        Returns: string;
      };
      st_asmarc21: { Args: { format?: string; geom: unknown }; Returns: string };
      st_asmvtgeom: {
        Args: {
          bounds: unknown;
          buffer?: number;
          clip_geom?: boolean;
          extent?: number;
          geom: unknown;
        };
        Returns: unknown;
      };
      st_assvg:
        | {
            Args: { geog: unknown; maxdecimaldigits?: number; rel?: number };
            Returns: string;
          }
        | {
            Args: { geom: unknown; maxdecimaldigits?: number; rel?: number };
            Returns: string;
          }
        | { Args: { '': string }; Returns: string };
      st_astext: { Args: { '': string }; Returns: string };
      st_astwkb:
        | {
            Args: {
              geom: unknown;
              prec?: number;
              prec_m?: number;
              prec_z?: number;
              with_boxes?: boolean;
              with_sizes?: boolean;
            };
            Returns: string;
          }
        | {
            Args: {
              geom: unknown[];
              ids: number[];
              prec?: number;
              prec_m?: number;
              prec_z?: number;
              with_boxes?: boolean;
              with_sizes?: boolean;
            };
            Returns: string;
          };
      st_asx3d: {
        Args: { geom: unknown; maxdecimaldigits?: number; options?: number };
        Returns: string;
      };
      st_azimuth:
        | { Args: { geog1: unknown; geog2: unknown }; Returns: number }
        | { Args: { geom1: unknown; geom2: unknown }; Returns: number };
      st_boundingdiagonal: {
        Args: { fits?: boolean; geom: unknown };
        Returns: unknown;
      };
      st_buffer:
        | {
            Args: { geom: unknown; options?: string; radius: number };
            Returns: unknown;
          }
        | {
            Args: { geom: unknown; quadsegs: number; radius: number };
            Returns: unknown;
          };
      st_centroid: { Args: { '': string }; Returns: unknown };
      st_clipbybox2d: {
        Args: { box: unknown; geom: unknown };
        Returns: unknown;
      };
      st_closestpoint: {
        Args: { geom1: unknown; geom2: unknown };
        Returns: unknown;
      };
      st_collect: { Args: { geom1: unknown; geom2: unknown }; Returns: unknown };
      st_concavehull: {
        Args: {
          param_allow_holes?: boolean;
          param_geom: unknown;
          param_pctconvex: number;
        };
        Returns: unknown;
      };
      st_contains: {
        Args: { geom1: unknown; geom2: unknown };
        Returns: boolean;
      };
      st_containsproperly: {
        Args: { geom1: unknown; geom2: unknown };
        Returns: boolean;
      };
      st_coorddim: { Args: { geometry: unknown }; Returns: number };
      st_coveredby:
        | { Args: { geog1: unknown; geog2: unknown }; Returns: boolean }
        | { Args: { geom1: unknown; geom2: unknown }; Returns: boolean };
      st_covers:
        | { Args: { geog1: unknown; geog2: unknown }; Returns: boolean }
        | { Args: { geom1: unknown; geom2: unknown }; Returns: boolean };
      st_crosses: { Args: { geom1: unknown; geom2: unknown }; Returns: boolean };
      st_curvetoline: {
        Args: { flags?: number; geom: unknown; tol?: number; toltype?: number };
        Returns: unknown;
      };
      st_delaunaytriangles: {
        Args: { flags?: number; g1: unknown; tolerance?: number };
        Returns: unknown;
      };
      st_difference: {
        Args: { geom1: unknown; geom2: unknown; gridsize?: number };
        Returns: unknown;
      };
      st_disjoint: {
        Args: { geom1: unknown; geom2: unknown };
        Returns: boolean;
      };
      st_distance:
        | {
            Args: { geog1: unknown; geog2: unknown; use_spheroid?: boolean };
            Returns: number;
          }
        | { Args: { geom1: unknown; geom2: unknown }; Returns: number };
      st_distancesphere:
        | { Args: { geom1: unknown; geom2: unknown }; Returns: number }
        | {
            Args: { geom1: unknown; geom2: unknown; radius: number };
            Returns: number;
          };
      st_distancespheroid: {
        Args: { geom1: unknown; geom2: unknown };
        Returns: number;
      };
      st_dwithin: {
        Args: {
          geog1: unknown;
          geog2: unknown;
          tolerance: number;
          use_spheroid?: boolean;
        };
        Returns: boolean;
      };
      st_equals: { Args: { geom1: unknown; geom2: unknown }; Returns: boolean };
      st_expand:
        | { Args: { box: unknown; dx: number; dy: number }; Returns: unknown }
        | {
            Args: { box: unknown; dx: number; dy: number; dz?: number };
            Returns: unknown;
          }
        | {
            Args: {
              dm?: number;
              dx: number;
              dy: number;
              dz?: number;
              geom: unknown;
            };
            Returns: unknown;
          };
      st_force3d: { Args: { geom: unknown; zvalue?: number }; Returns: unknown };
      st_force3dm: {
        Args: { geom: unknown; mvalue?: number };
        Returns: unknown;
      };
      st_force3dz: {
        Args: { geom: unknown; zvalue?: number };
        Returns: unknown;
      };
      st_force4d: {
        Args: { geom: unknown; mvalue?: number; zvalue?: number };
        Returns: unknown;
      };
      st_generatepoints:
        | { Args: { area: unknown; npoints: number }; Returns: unknown }
        | {
            Args: { area: unknown; npoints: number; seed: number };
            Returns: unknown;
          };
      st_geogfromtext: { Args: { '': string }; Returns: unknown };
      st_geographyfromtext: { Args: { '': string }; Returns: unknown };
      st_geohash:
        | { Args: { geog: unknown; maxchars?: number }; Returns: string }
        | { Args: { geom: unknown; maxchars?: number }; Returns: string };
      st_geomcollfromtext: { Args: { '': string }; Returns: unknown };
      st_geometricmedian: {
        Args: {
          fail_if_not_converged?: boolean;
          g: unknown;
          max_iter?: number;
          tolerance?: number;
        };
        Returns: unknown;
      };
      st_geometryfromtext: { Args: { '': string }; Returns: unknown };
      st_geomfromewkt: { Args: { '': string }; Returns: unknown };
      st_geomfromgeojson:
        | { Args: { '': Json }; Returns: unknown }
        | { Args: { '': Json }; Returns: unknown }
        | { Args: { '': string }; Returns: unknown };
      st_geomfromgml: { Args: { '': string }; Returns: unknown };
      st_geomfromkml: { Args: { '': string }; Returns: unknown };
      st_geomfrommarc21: { Args: { marc21xml: string }; Returns: unknown };
      st_geomfromtext: { Args: { '': string }; Returns: unknown };
      st_gmltosql: { Args: { '': string }; Returns: unknown };
      st_hasarc: { Args: { geometry: unknown }; Returns: boolean };
      st_hausdorffdistance: {
        Args: { geom1: unknown; geom2: unknown };
        Returns: number;
      };
      st_hexagon: {
        Args: { cell_i: number; cell_j: number; origin?: unknown; size: number };
        Returns: unknown;
      };
      st_hexagongrid: {
        Args: { bounds: unknown; size: number };
        Returns: Record<string, unknown>[];
      };
      st_interpolatepoint: {
        Args: { line: unknown; point: unknown };
        Returns: number;
      };
      st_intersection: {
        Args: { geom1: unknown; geom2: unknown; gridsize?: number };
        Returns: unknown;
      };
      st_intersects:
        | { Args: { geog1: unknown; geog2: unknown }; Returns: boolean }
        | { Args: { geom1: unknown; geom2: unknown }; Returns: boolean };
      st_isvaliddetail: {
        Args: { flags?: number; geom: unknown };
        Returns: Database['extensions']['CompositeTypes']['valid_detail'];
        SetofOptions: {
          from: '*';
          to: 'valid_detail';
          isOneToOne: true;
          isSetofReturn: false;
        };
      };
      st_length:
        | { Args: { geog: unknown; use_spheroid?: boolean }; Returns: number }
        | { Args: { '': string }; Returns: number };
      st_letters: { Args: { font?: Json; letters: string }; Returns: unknown };
      st_linecrossingdirection: {
        Args: { line1: unknown; line2: unknown };
        Returns: number;
      };
      st_linefromencodedpolyline: {
        Args: { nprecision?: number; txtin: string };
        Returns: unknown;
      };
      st_linefromtext: { Args: { '': string }; Returns: unknown };
      st_linelocatepoint: {
        Args: { geom1: unknown; geom2: unknown };
        Returns: number;
      };
      st_linetocurve: { Args: { geometry: unknown }; Returns: unknown };
      st_locatealong: {
        Args: { geometry: unknown; leftrightoffset?: number; measure: number };
        Returns: unknown;
      };
      st_locatebetween: {
        Args: {
          frommeasure: number;
          geometry: unknown;
          leftrightoffset?: number;
          tomeasure: number;
        };
        Returns: unknown;
      };
      st_locatebetweenelevations: {
        Args: { fromelevation: number; geometry: unknown; toelevation: number };
        Returns: unknown;
      };
      st_longestline: {
        Args: { geom1: unknown; geom2: unknown };
        Returns: unknown;
      };
      st_makebox2d: {
        Args: { geom1: unknown; geom2: unknown };
        Returns: unknown;
      };
      st_makeline: {
        Args: { geom1: unknown; geom2: unknown };
        Returns: unknown;
      };
      st_makevalid: {
        Args: { geom: unknown; params: string };
        Returns: unknown;
      };
      st_maxdistance: {
        Args: { geom1: unknown; geom2: unknown };
        Returns: number;
      };
      st_minimumboundingcircle: {
        Args: { inputgeom: unknown; segs_per_quarter?: number };
        Returns: unknown;
      };
      st_mlinefromtext: { Args: { '': string }; Returns: unknown };
      st_mpointfromtext: { Args: { '': string }; Returns: unknown };
      st_mpolyfromtext: { Args: { '': string }; Returns: unknown };
      st_multilinestringfromtext: { Args: { '': string }; Returns: unknown };
      st_multipointfromtext: { Args: { '': string }; Returns: unknown };
      st_multipolygonfromtext: { Args: { '': string }; Returns: unknown };
      st_node: { Args: { g: unknown }; Returns: unknown };
      st_normalize: { Args: { geom: unknown }; Returns: unknown };
      st_offsetcurve: {
        Args: { distance: number; line: unknown; params?: string };
        Returns: unknown;
      };
      st_orderingequals: {
        Args: { geom1: unknown; geom2: unknown };
        Returns: boolean;
      };
      st_overlaps: {
        Args: { geom1: unknown; geom2: unknown };
        Returns: boolean;
      };
      st_perimeter: {
        Args: { geog: unknown; use_spheroid?: boolean };
        Returns: number;
      };
      st_pointfromtext: { Args: { '': string }; Returns: unknown };
      st_pointm: {
        Args: {
          mcoordinate: number;
          srid?: number;
          xcoordinate: number;
          ycoordinate: number;
        };
        Returns: unknown;
      };
      st_pointz: {
        Args: {
          srid?: number;
          xcoordinate: number;
          ycoordinate: number;
          zcoordinate: number;
        };
        Returns: unknown;
      };
      st_pointzm: {
        Args: {
          mcoordinate: number;
          srid?: number;
          xcoordinate: number;
          ycoordinate: number;
          zcoordinate: number;
        };
        Returns: unknown;
      };
      st_polyfromtext: { Args: { '': string }; Returns: unknown };
      st_polygonfromtext: { Args: { '': string }; Returns: unknown };
      st_project: {
        Args: { azimuth: number; distance: number; geog: unknown };
        Returns: unknown;
      };
      st_quantizecoordinates: {
        Args: {
          g: unknown;
          prec_m?: number;
          prec_x: number;
          prec_y?: number;
          prec_z?: number;
        };
        Returns: unknown;
      };
      st_reduceprecision: {
        Args: { geom: unknown; gridsize: number };
        Returns: unknown;
      };
      st_relate: { Args: { geom1: unknown; geom2: unknown }; Returns: string };
      st_removerepeatedpoints: {
        Args: { geom: unknown; tolerance?: number };
        Returns: unknown;
      };
      st_segmentize: {
        Args: { geog: unknown; max_segment_length: number };
        Returns: unknown;
      };
      st_setsrid:
        | { Args: { geog: unknown; srid: number }; Returns: unknown }
        | { Args: { geom: unknown; srid: number }; Returns: unknown };
      st_sharedpaths: {
        Args: { geom1: unknown; geom2: unknown };
        Returns: unknown;
      };
      st_shortestline: {
        Args: { geom1: unknown; geom2: unknown };
        Returns: unknown;
      };
      st_simplifypolygonhull: {
        Args: { geom: unknown; is_outer?: boolean; vertex_fraction: number };
        Returns: unknown;
      };
      st_split: { Args: { geom1: unknown; geom2: unknown }; Returns: unknown };
      st_square: {
        Args: { cell_i: number; cell_j: number; origin?: unknown; size: number };
        Returns: unknown;
      };
      st_squaregrid: {
        Args: { bounds: unknown; size: number };
        Returns: Record<string, unknown>[];
      };
      st_srid:
        { Args: { geog: unknown }; Returns: number } | { Args: { geom: unknown }; Returns: number };
      st_subdivide: {
        Args: { geom: unknown; gridsize?: number; maxvertices?: number };
        Returns: unknown[];
      };
      st_swapordinates: {
        Args: { geom: unknown; ords: unknown };
        Returns: unknown;
      };
      st_symdifference: {
        Args: { geom1: unknown; geom2: unknown; gridsize?: number };
        Returns: unknown;
      };
      st_symmetricdifference: {
        Args: { geom1: unknown; geom2: unknown };
        Returns: unknown;
      };
      st_tileenvelope: {
        Args: {
          bounds?: unknown;
          margin?: number;
          x: number;
          y: number;
          zoom: number;
        };
        Returns: unknown;
      };
      st_touches: { Args: { geom1: unknown; geom2: unknown }; Returns: boolean };
      st_transform:
        | {
            Args: { from_proj: string; geom: unknown; to_proj: string };
            Returns: unknown;
          }
        | {
            Args: { from_proj: string; geom: unknown; to_srid: number };
            Returns: unknown;
          }
        | { Args: { geom: unknown; to_proj: string }; Returns: unknown };
      st_triangulatepolygon: { Args: { g1: unknown }; Returns: unknown };
      st_union:
        | { Args: { geom1: unknown; geom2: unknown }; Returns: unknown }
        | {
            Args: { geom1: unknown; geom2: unknown; gridsize: number };
            Returns: unknown;
          };
      st_voronoilines: {
        Args: { extend_to?: unknown; g1: unknown; tolerance?: number };
        Returns: unknown;
      };
      st_voronoipolygons: {
        Args: { extend_to?: unknown; g1: unknown; tolerance?: number };
        Returns: unknown;
      };
      st_within: { Args: { geom1: unknown; geom2: unknown }; Returns: boolean };
      st_wkbtosql: { Args: { wkb: string }; Returns: unknown };
      st_wkttosql: { Args: { '': string }; Returns: unknown };
      st_wrapx: {
        Args: { geom: unknown; move: number; wrap: number };
        Returns: unknown;
      };
      unlockrows: { Args: { '': string }; Returns: number };
      updategeometrysrid: {
        Args: {
          catalogn_name: string;
          column_name: string;
          new_srid_in: number;
          schema_name: string;
          table_name: string;
        };
        Returns: string;
      };
      uuid_generate_v1: { Args: never; Returns: string };
      uuid_generate_v1mc: { Args: never; Returns: string };
      uuid_generate_v3: {
        Args: { name: string; namespace: string };
        Returns: string;
      };
      uuid_generate_v4: { Args: never; Returns: string };
      uuid_generate_v5: {
        Args: { name: string; namespace: string };
        Returns: string;
      };
      uuid_nil: { Args: never; Returns: string };
      uuid_ns_dns: { Args: never; Returns: string };
      uuid_ns_oid: { Args: never; Returns: string };
      uuid_ns_url: { Args: never; Returns: string };
      uuid_ns_x500: { Args: never; Returns: string };
    };
    Enums: {
      [_ in never]: never;
    };
    CompositeTypes: {
      geometry_dump: {
        path: number[] | null;
        geom: unknown;
      };
      valid_detail: {
        valid: boolean | null;
        reason: string | null;
        location: unknown;
      };
    };
  };
  private: {
    Tables: {
      [_ in never]: never;
    };
    Views: {
      public_posts: {
        Row: {
          author_id: string | null;
          comments_off: boolean | null;
          day_rank: number | null;
          id: string | null;
          place_id: string | null;
          published_on: string | null;
          tags: string[] | null;
          text: string | null;
          visited_month: string | null;
        };
        Relationships: [];
      };
    };
    Functions: {
      account_hmac: { Args: { p_value: string }; Returns: string };
      activate_post_rating: { Args: { p_post: string }; Returns: boolean };
      add_staff: {
        Args: { p_login: string; p_reason: string; p_role: string };
        Returns: undefined;
      };
      alert_founders: {
        Args: { p_kind: string; p_ref: string };
        Returns: string;
      };
      analytics_event_names: { Args: never; Returns: string[] };
      analytics_id: { Args: { p_member: string }; Returns: string };
      analytics_props_ok: { Args: { p_props: Json }; Returns: boolean };
      apply_due_recovery_email_changes: { Args: never; Returns: number };
      apply_overture_import: {
        Args: { p_min_confidence?: number; p_release: string };
        Returns: Json;
      };
      apply_recovery_email_change: {
        Args: { p_change?: string; p_member: string };
        Returns: boolean;
      };
      apply_sanction: {
        Args: { p_kind: string; p_member: string; p_until?: string };
        Returns: Json;
      };
      approve_held_edit: {
        Args: { p_target: string; p_text_hash: string };
        Returns: undefined;
      };
      ask_did_you_go: { Args: { p_slice?: number }; Returns: number };
      b64url_decode: { Args: { p_text: string }; Returns: string };
      b64url_encode: { Args: { p_data: string }; Returns: string };
      bad_request: { Args: never; Returns: undefined };
      burst_check: { Args: never; Returns: number };
      can_view: { Args: { p_post: string; p_viewer: string }; Returns: boolean };
      check_rate: {
        Args: { p_action: string; p_key: string };
        Returns: undefined;
      };
      check_risky_text: { Args: { p_text: string }; Returns: boolean };
      clean_email: { Args: { p_email: string }; Returns: string };
      clean_place_name: { Args: { p_name: string }; Returns: string };
      cleanup: { Args: never; Returns: Json };
      combining_marks: { Args: never; Returns: string };
      comment_shown: {
        Args: {
          p_made_private: boolean;
          p_post_audience: string;
          p_post_author: string;
          p_status: string;
          p_viewer: string;
          p_writer: string;
        };
        Returns: boolean;
      };
      config_shape_ok: {
        Args: { p_key: string; p_new: Json; p_old: Json };
        Returns: boolean;
      };
      cursor_keys: {
        Args: never;
        Returns: {
          secret: string;
          tag: string;
        }[];
      };
      decode_cursor: {
        Args: { p_cursor: string; p_kind: string };
        Returns: Json;
      };
      delete_beta_events: { Args: { p_through: string }; Returns: number };
      device_required: { Args: never; Returns: undefined };
      drop_from_inbox: {
        Args: { p_author: string; p_member: string };
        Returns: undefined;
      };
      edge_keys: {
        Args: never;
        Returns: {
          secret: string;
          tag: string;
        }[];
      };
      eligible_public_posts: {
        Args: never;
        Returns: {
          author_id: string;
          created_at: string;
          has_photo: boolean;
          place_id: string;
          post_id: string;
          tags: string[];
          visited_on: string;
        }[];
      };
      encode_cursor: {
        Args: { p_kind: string; p_position: Json };
        Returns: string;
      };
      end_all_sessions: { Args: { p_member: string }; Returns: number };
      erase_rejected_places: { Args: never; Returns: number };
      expire_unattached_photos: { Args: never; Returns: number };
      feed_item: { Args: { p_post: string; p_viewer: string }; Returns: Json };
      feed_settings: {
        Args: never;
        Returns: {
          gravity: number;
          near_days: number;
          radius_m: number;
          strip_days: number;
        }[];
      };
      followed_went: {
        Args: { p_limit: number; p_place: string; p_viewer: string };
        Returns: Json;
      };
      followers_of: { Args: { p_author: string }; Returns: string[] };
      friends_among: {
        Args: { p_member: string; p_picks: string[] };
        Returns: string[];
      };
      health_facts: { Args: never; Returns: Json };
      hide_comments_between: {
        Args: { p_a: string; p_b: string };
        Returns: number;
      };
      hold_post: {
        Args: { p_post: string; p_reason: string };
        Returns: undefined;
      };
      identity_hmac: { Args: { p_phone: string }; Returns: string };
      in_quiet_hours: {
        Args: { p_at: string; p_time_zone: string };
        Returns: boolean;
      };
      invisible_chars: { Args: never; Returns: string };
      is_blocked: { Args: { p_a: string; p_b: string }; Returns: boolean };
      is_clean_text: {
        Args: { p_allow_newlines: boolean; p_text: string };
        Returns: boolean;
      };
      is_follower: {
        Args: { p_author: string; p_viewer: string };
        Returns: boolean;
      };
      is_friend: { Args: { p_a: string; p_b: string }; Returns: boolean };
      is_muted: {
        Args: { p_author: string; p_viewer: string };
        Returns: boolean;
      };
      is_reserved_name: { Args: { p_name: string }; Returns: boolean };
      lagos_date: { Args: { p_at?: string }; Returns: string };
      last_used_at: { Args: { p_member: string }; Returns: string };
      log_event: {
        Args: { p_member?: string; p_name: string; p_props: Json };
        Returns: undefined;
      };
      log_revocation: {
        Args: { p_ids: string[]; p_kind: string; p_new_value?: string };
        Returns: undefined;
      };
      mark_cohort: {
        Args: { p_cohort: string; p_is_team: boolean; p_member: string };
        Returns: undefined;
      };
      mark_revocations_exported: {
        Args: { p_through: unknown };
        Returns: undefined;
      };
      may_go_live: { Args: { p_post: string }; Returns: boolean };
      measure: { Args: { p_count: number; p_members: number }; Returns: Json };
      member_clock: {
        Args: { p_at: string; p_time_zone: string };
        Returns: string;
      };
      merge_places: {
        Args: { p_from: string; p_into: string };
        Returns: string;
      };
      new_invite_code: { Args: never; Returns: string };
      new_public_id: { Args: never; Returns: string };
      normalise_text: { Args: { p_text: string }; Returns: string };
      not_found: { Args: never; Returns: undefined };
      notification_showable: {
        Args: {
          p_notification: Database['app']['Tables']['notifications']['Row'];
        };
        Returns: boolean;
      };
      notify: {
        Args: {
          p_actor?: string;
          p_member: string;
          p_ref: string;
          p_type: string;
        };
        Returns: undefined;
      };
      open_item: {
        Args: {
          p_due_at: string;
          p_kind: string;
          p_note: string;
          p_ref: string;
          p_safety: boolean;
          p_source: string;
        };
        Returns: string;
      };
      overture_category: {
        Args: { p_overture_category: string };
        Returns: string;
      };
      own_settings: { Args: { p_member: string }; Returns: Json };
      photo_keys: {
        Args: { p_family: string };
        Returns: {
          secret: string;
          tag: string;
        }[];
      };
      pin_category_ok: { Args: { p_category: string }; Returns: boolean };
      pin_feature: {
        Args: { p_place: string; p_properties: Json };
        Returns: Json;
      };
      pin_point: { Args: { p_lat: number; p_lng: number }; Returns: unknown };
      place_card: { Args: { p_place: string }; Returns: Json };
      place_post_brief: { Args: { p_post: string }; Returns: Json };
      place_summary: { Args: { p_place: string }; Returns: Json };
      place_visible: {
        Args: { p_place: string; p_viewer: string };
        Returns: boolean;
      };
      place_visible_posts: {
        Args: {
          p_limit: number;
          p_place: string;
          p_viewer: string;
          p_with_photo: boolean;
        };
        Returns: {
          author_id: string;
          day_rank: number;
          followed: boolean;
          post_id: string;
          published_on: string;
        }[];
      };
      post_publish_at: {
        Args: { p_delay_minutes: number; p_timer: string };
        Returns: string;
      };
      post_score: {
        Args: {
          p_gravity: number;
          p_like_weight: number;
          p_published_on: string;
        };
        Returns: number;
      };
      profile_required: { Args: never; Returns: undefined };
      publish_due_posts: { Args: never; Returns: Json };
      publish_post: { Args: { p_post: string }; Returns: string };
      purge_abuse_signals: { Args: never; Returns: number };
      purge_audit_log: { Args: never; Returns: number };
      purge_deleted_comments: { Args: never; Returns: number };
      purge_moderation: { Args: never; Returns: number };
      purge_rate_buckets: { Args: never; Returns: number };
      purge_revocation_log: { Args: never; Returns: number };
      queue_email: {
        Args: {
          p_kind: string;
          p_member: string;
          p_request?: string;
          p_to_cipher?: string;
        };
        Returns: undefined;
      };
      queue_review: {
        Args: { p_kind: string; p_note: string; p_ref: string };
        Returns: string;
      };
      ranked_nearby: {
        Args: {
          p_after_on: string;
          p_after_post: string;
          p_after_rank: number;
          p_after_score: number;
          p_days: number;
          p_lat: number;
          p_limit: number;
          p_lng: number;
          p_viewer: string;
        };
        Returns: {
          day_rank: number;
          post_id: string;
          published_on: string;
          score: number;
        }[];
      };
      rating_counts: {
        Args: {
          p_member: string;
          p_place: string;
          p_source: string;
          p_source_id: string;
        };
        Returns: boolean;
      };
      reaction_summary: {
        Args: { p_post: string; p_viewer: string };
        Returns: Json;
      };
      reactions_open: {
        Args: { p_action: string; p_member: string };
        Returns: boolean;
      };
      recovery_email_key: { Args: never; Returns: string };
      refresh_place_stats: { Args: { p_all?: boolean }; Returns: number };
      refresh_post_ranks: { Args: never; Returns: number };
      remove_staff: {
        Args: { p_login: string; p_reason: string };
        Returns: undefined;
      };
      report_target: {
        Args: { p_id: string; p_reporter: string; p_type: string };
        Returns: string;
      };
      require_edge: { Args: never; Returns: undefined };
      require_edge_or_member: { Args: never; Returns: string };
      require_member: { Args: never; Returns: string };
      require_session: { Args: never; Returns: string };
      require_staff: {
        Args: {
          p_action: string;
          p_founder_only?: boolean;
          p_reason?: string;
          p_targets?: string[];
        };
        Returns: string;
      };
      resolve_place: { Args: { p_place: string }; Returns: string };
      resolve_place_import_review: {
        Args: { p_place?: string; p_resolution: string; p_review: number };
        Returns: string;
      };
      resolve_public_id: { Args: { p_public_id: string }; Returns: string };
      revocations_to_export: {
        Args: never;
        Returns: {
          at: string;
          id: number;
          ids: string[];
          kind: string;
          new_value: string;
          xact: unknown;
        }[];
      };
      rules_required: { Args: never; Returns: undefined };
      same_place_candidates: {
        Args: {
          p_exclude?: string[];
          p_member: string;
          p_metres: number;
          p_name: string;
          p_point: unknown;
        };
        Returns: {
          category_id: string;
          id: string;
          metres: number;
          name: string;
          public_id: string;
          status: string;
        }[];
      };
      saves_open: { Args: { p_member: string }; Returns: boolean };
      seed_inbox: {
        Args: { p_author: string; p_follower: string };
        Returns: undefined;
      };
      set_app_config: { Args: { p_key: string; p_value: Json }; Returns: Json };
      set_comment_state: {
        Args: { p_action: string; p_comment: string };
        Returns: string;
      };
      set_member_status: {
        Args: { p_member: string; p_status: string };
        Returns: undefined;
      };
      set_post_picks: {
        Args: { p_picks: string[]; p_post: string };
        Returns: number;
      };
      set_post_state: {
        Args: { p_action: string; p_post: string };
        Returns: string;
      };
      set_rating_status: {
        Args: { p_rating: string; p_status: string };
        Returns: string;
      };
      sign_photo_export_url: {
        Args: { p_member: string; p_photo: string };
        Returns: string;
      };
      sign_photo_path: {
        Args: { p_expires: number; p_family: string; p_path: string };
        Returns: string;
      };
      sign_photo_token: {
        Args: { p_payload: string; p_secret: string };
        Returns: string;
      };
      sign_photo_url: {
        Args: { p_photo: string; p_size: string; p_viewer: string };
        Returns: string;
      };
      signal_weight: {
        Args: { p_member: string; p_place: string };
        Returns: number;
      };
      signed_out: { Args: never; Returns: undefined };
      summarise_tags: {
        Args: { p_counts: Json; p_margin: number; p_opposites: Json };
        Returns: Json;
      };
      take_audience_snapshot: { Args: { p_post: string }; Returns: undefined };
      take_rating: {
        Args: {
          p_member: string;
          p_place: string;
          p_price_bucket: string;
          p_source: string;
          p_source_id: string;
          p_verdict: string;
        };
        Returns: Json;
      };
      too_many: { Args: never; Returns: undefined };
      ui_event_props: { Args: { p_name: string; p_props: Json }; Returns: Json };
      unmerge_places: { Args: { p_merge: string }; Returns: undefined };
      username_skeleton: { Args: { p_name: string }; Returns: string };
      verify_receipt: {
        Args: { p_member: string; p_receipt: string };
        Returns: string;
      };
      weekly_report: { Args: { p_week_end?: string }; Returns: Json };
    };
    Enums: {
      [_ in never]: never;
    };
    CompositeTypes: {
      [_ in never]: never;
    };
  };
  public: {
    Tables: {
      [_ in never]: never;
    };
    Views: {
      [_ in never]: never;
    };
    Functions: {
      [_ in never]: never;
    };
    Enums: {
      [_ in never]: never;
    };
    CompositeTypes: {
      [_ in never]: never;
    };
  };
};

type DatabaseWithoutInternals = Omit<Database, '__InternalSupabase'>;

type DefaultSchema = DatabaseWithoutInternals[Extract<keyof Database, 'public'>];

export type Tables<
  DefaultSchemaTableNameOrOptions extends
    | keyof (DefaultSchema['Tables'] & DefaultSchema['Views'])
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals;
  }
    ? keyof (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions['schema']]['Tables'] &
        DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions['schema']]['Views'])
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals;
}
  ? (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions['schema']]['Tables'] &
      DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions['schema']]['Views'])[TableName] extends {
      Row: infer R;
    }
    ? R
    : never
  : DefaultSchemaTableNameOrOptions extends keyof (DefaultSchema['Tables'] & DefaultSchema['Views'])
    ? (DefaultSchema['Tables'] & DefaultSchema['Views'])[DefaultSchemaTableNameOrOptions] extends {
        Row: infer R;
      }
      ? R
      : never
    : never;

export type TablesInsert<
  DefaultSchemaTableNameOrOptions extends
    keyof DefaultSchema['Tables'] | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals;
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions['schema']]['Tables']
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals;
}
  ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions['schema']]['Tables'][TableName] extends {
      Insert: infer I;
    }
    ? I
    : never
  : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema['Tables']
    ? DefaultSchema['Tables'][DefaultSchemaTableNameOrOptions] extends {
        Insert: infer I;
      }
      ? I
      : never
    : never;

export type TablesUpdate<
  DefaultSchemaTableNameOrOptions extends
    keyof DefaultSchema['Tables'] | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals;
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions['schema']]['Tables']
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals;
}
  ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions['schema']]['Tables'][TableName] extends {
      Update: infer U;
    }
    ? U
    : never
  : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema['Tables']
    ? DefaultSchema['Tables'][DefaultSchemaTableNameOrOptions] extends {
        Update: infer U;
      }
      ? U
      : never
    : never;

export type Enums<
  DefaultSchemaEnumNameOrOptions extends
    keyof DefaultSchema['Enums'] | { schema: keyof DatabaseWithoutInternals },
  EnumName extends (DefaultSchemaEnumNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals;
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions['schema']]['Enums']
    : never) = never,
> = DefaultSchemaEnumNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals;
}
  ? DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions['schema']]['Enums'][EnumName]
  : DefaultSchemaEnumNameOrOptions extends keyof DefaultSchema['Enums']
    ? DefaultSchema['Enums'][DefaultSchemaEnumNameOrOptions]
    : never;

export type CompositeTypes<
  PublicCompositeTypeNameOrOptions extends
    keyof DefaultSchema['CompositeTypes'] | { schema: keyof DatabaseWithoutInternals },
  CompositeTypeName extends (PublicCompositeTypeNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals;
  }
    ? keyof DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions['schema']]['CompositeTypes']
    : never) = never,
> = PublicCompositeTypeNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals;
}
  ? DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions['schema']]['CompositeTypes'][CompositeTypeName]
  : PublicCompositeTypeNameOrOptions extends keyof DefaultSchema['CompositeTypes']
    ? DefaultSchema['CompositeTypes'][PublicCompositeTypeNameOrOptions]
    : never;

export const Constants = {
  admin_api: {
    Enums: {},
  },
  analytics: {
    Enums: {},
  },
  api: {
    Enums: {},
  },
  app: {
    Enums: {},
  },
  extensions: {
    Enums: {},
  },
  private: {
    Enums: {},
  },
  public: {
    Enums: {},
  },
} as const;
