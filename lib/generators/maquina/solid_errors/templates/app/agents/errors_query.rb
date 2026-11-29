# Read-only queries over the Solid Errors store, shaped for agent consumption.
#
# This layer NEVER writes. Every context hash and job argument list passes
# through ErrorRedactor before leaving this class.
#
# Failed background jobs reach Solid Errors through the Rails error reporter and
# carry the job class/arguments attached by ApplicationJob's around_perform hook,
# so a single read here covers both request and job failures. Request errors
# carry who and where (user_id, account_id, request_id, path, method), attached
# by config/initializers/error_context.rb.
#
# Solid Errors keeps no counter columns: an error is a row in solid_errors and
# each time it happened is a row in solid_errors_occurrences. Occurrence counts
# and last-seen times are computed here, one grouped query per page.
class ErrorsQuery
  DEFAULT_LIMIT = 25
  TOP_LIMIT = 10
  BACKTRACE_LIMIT = 50
  # How far back a user or account filter looks when no `since` is given.
  FILTER_WINDOW = 7.days
  # Occurrences read, newest first, to match a user or account filter.
  FILTER_SCAN_LIMIT = 5_000
  REQUEST_KEYS = %w[request_id method path user_id account_id].freeze

  class << self
    # Unresolved errors, the most recently seen first. With user_id or
    # account_id, only errors with an occurrence carrying that id since `since`
    # (FILTER_WINDOW ago by default); with only `since`, errors seen since then.
    def unresolved(limit: DEFAULT_LIMIT, user_id: nil, account_id: nil, since: nil)
      last_seen = SolidErrors::Occurrence.where("solid_errors_occurrences.error_id = solid_errors.id").select("MAX(created_at)")
      errors = SolidErrors::Error.unresolved
      errors = errors.where(id: matching_error_ids(user_id:, account_id:, since:)) if user_id || account_id || since

      summaries(
        errors
          .order(Arel.sql("(#{last_seen.to_sql}) DESC"), id: :desc)
          .limit(limit)
      )
    end

    # Unresolved errors with the most occurrences, busiest first.
    def top(limit: TOP_LIMIT)
      ids = SolidErrors::Occurrence.joins(:error).merge(SolidErrors::Error.unresolved)
        .group(:error_id).order(Arel.sql("COUNT(*) DESC"), :error_id)
        .limit(limit).pluck(:error_id)

      summaries(SolidErrors::Error.where(id: ids).index_by(&:id).values_at(*ids).compact)
    end

    def find(fingerprint)
      detail(SolidErrors::Error.find_by!(fingerprint: fingerprint.to_s))
    end

    private

    # The context column is JSON, and reading a key out of it is different SQL on
    # each database, so the time window is filtered in SQL and the ids are
    # matched in Ruby over at most FILTER_SCAN_LIMIT occurrences.
    def matching_error_ids(user_id:, account_id:, since:)
      occurrences = SolidErrors::Occurrence.where(created_at: (since || FILTER_WINDOW.ago)..)
      return occurrences.distinct.pluck(:error_id) unless user_id || account_id

      occurrences.order(id: :desc).limit(FILTER_SCAN_LIMIT).pluck(:error_id, :context).filter_map do |error_id, context|
        context = (context || {}).with_indifferent_access
        next if user_id && context[:user_id].to_s != user_id.to_s
        next if account_id && context[:account_id].to_s != account_id.to_s

        error_id
      end.uniq
    end

    def summaries(errors)
      errors = errors.to_a
      occurrences = SolidErrors::Occurrence.where(error_id: errors.map(&:id)).group(:error_id)
      counts = occurrences.count
      last_seen = occurrences.maximum(:created_at)
      latest = latest_occurrences(errors)

      errors.map do |error|
        summary(error, occurrences: counts[error.id].to_i, last_seen: last_seen[error.id], latest: latest[error.id])
      end
    end

    def summary(error, occurrences:, last_seen:, latest:)
      {
        fingerprint: error.fingerprint,
        exception: error.exception_class,
        message: error.message,
        occurrences: occurrences,
        last_seen: last_seen,
        request: request_context(latest),
        job: job_context(latest)
      }.compact
    end

    def detail(error)
      occurrence = error.occurrences.order(created_at: :desc, id: :desc).first

      summaries([error]).first.merge(
        severity: error.severity,
        source: error.source,
        context: ErrorRedactor.redact(occurrence&.context || {}),
        backtrace: backtrace_lines(occurrence)
      ).compact
    end

    # The newest occurrence of each error, keyed by error id: one query for the
    # ids, one for the rows.
    def latest_occurrences(errors)
      ids = SolidErrors::Occurrence.where(error_id: errors.map(&:id)).group(:error_id).maximum(:id).values
      SolidErrors::Occurrence.where(id: ids).index_by(&:error_id)
    end

    # Surfaces the job class, redacted arguments, and job_id attached by the
    # ApplicationJob hook. Returns nil for request-sourced errors so the caller
    # can tell a job failure from a controller failure.
    def job_context(occurrence)
      context = (occurrence&.context || {}).with_indifferent_access
      return unless (job_class = context[:active_job])

      {
        class: job_class,
        arguments: ErrorRedactor.redact(context[:arguments]),
        job_id: context[:job_id]
      }.compact
    end

    # Who and where the newest occurrence happened, as error_context.rb tagged
    # it. Returns nil when it carries none of those keys (a job, or an error
    # recorded before the initializer existed).
    def request_context(occurrence)
      context = (occurrence&.context || {}).stringify_keys.slice(*REQUEST_KEYS).compact
      ErrorRedactor.redact(context).presence
    end

    # Solid Errors stores the backtrace as text, one frame per line.
    def backtrace_lines(occurrence)
      occurrence&.backtrace.to_s.lines.map(&:strip).reject(&:empty?).first(BACKTRACE_LIMIT)
    end
  end
end
