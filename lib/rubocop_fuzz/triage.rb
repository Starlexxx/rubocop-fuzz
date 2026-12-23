# frozen_string_literal: true

require 'json'
require 'yaml'

module RuboCopFuzz
  # Partitions grouped findings into new / regression / known-open buckets
  # using known_issues.yml and renders the nightly issue body.
  class Triage
    Entry = Struct.new(:pr, :status, :note, :signatures, :signature_regex, :cops, :exact_cops, keyword_init: true)

    def initialize(findings, known_path:, cops: nil, exclude_cops: nil)
      @cops = cops
      @findings = findings
      @findings = @findings.select { |f| f['cops'].any? { |c| c.match?(cops) } } if cops
      @findings = @findings.reject { |f| f['cops'].any? { |c| c.match?(exclude_cops) } } if exclude_cops
      @entries = load_entries(known_path)
    end

    def buckets
      @buckets ||= begin
        result = { new: [], regression: [], known: [] }
        grouped.each do |group|
          entry = match_entry(group)
          if entry.nil?
            result[:new] << group
          elsif entry.status == 'merged'
            result[:regression] << group.merge(entry: entry)
          else
            result[:known] << group.merge(entry: entry)
          end
        end
        result
      end
    end

    def body
      new_groups = buckets[:new]
      regressions = buckets[:regression]
      known = buckets[:known]

      lines = ["Nightly fuzz run: #{@findings.size} finding(s), #{grouped.size} unique group(s): " \
               "#{new_groups.size} new, #{regressions.size} regression(s), " \
               "#{known.size} known with open PRs.", '']
      lines.concat(section('New', new_groups))
      lines.concat(section('Regressions (signature reappeared after a merged fix)', regressions))
      lines.concat(known_section(known))
      lines.join("\n")
    end

    def grouped
      @grouped ||= @findings
                   .group_by { |f| [f['type'], f['cops'].sort, f['signature']] }
                   .map do |(type, cops, signature), items|
                     { type: type, cops: cops, signature: signature, count: items.size,
                       files: items.map { |f| f['file'] }.compact.uniq,
                       sample: items.first }
                   end
                   .sort_by { |g| [-g[:files].size, -g[:count]] }
    end

    private

    def load_entries(path)
      return [] unless path && File.exist?(path)

      YAML.safe_load_file(path).to_a.map do |raw|
        Entry.new(pr: raw['pr'], status: raw['status'], note: raw['note'],
                  signatures: raw['signatures'] || [],
                  signature_regex: raw['signature_regex'] && Regexp.new(raw['signature_regex']),
                  cops: raw['cops'] || [], exact_cops: raw['exact_cops'])
      end
    end

    def match_entry(group)
      signature = group[:signature]
      @entries.find do |entry|
        next false unless (entry.cops - group[:cops]).empty?
        next false if entry.exact_cops && (group[:cops] - entry.cops).any?

        entry.signatures.include?(signature) || entry.signature_regex&.match?(signature)
      end
    end

    def section(title, groups)
      return [] if groups.empty?

      lines = ["## #{title}", '', '| files | hits | type | cops | signature |', '|---|---|---|---|---|']
      groups.first(30).each do |g|
        pr = g[:entry] ? " (#{pr_ref(g[:entry].pr)})" : ''
        lines << "| #{g[:files].size} | #{g[:count]} | #{g[:type]} | #{cops_cell(g[:cops])} | " \
                 "`#{truncate(g[:signature])}`#{pr} |"
      end
      lines << "… #{groups.size - 30} more group(s) omitted" if groups.size > 30
      lines << ''
      lines
    end

    def known_section(groups)
      return [] if groups.empty?

      lines = ['<details><summary>Known findings with open PRs ' \
               "(#{groups.sum { |g| g[:count] }} finding(s) in #{groups.size} group(s))</summary>", '']
      groups.group_by { |g| g[:entry].pr }.each do |pr, prs_groups|
        hits = prs_groups.sum { |g| g[:count] }
        note = prs_groups.first[:entry].note
        lines << "- #{pr_ref(pr)} — #{note}: " \
                 "#{prs_groups.size} group(s), #{hits} finding(s)"
      end
      lines << ''
      lines << '</details>'
      lines
    end

    # Cops matching the filter when one is set, otherwise the first few. The
    # count includes the filtered-out cops, which may hold the actual cause.
    def cops_cell(cops)
      shown = (@cops ? cops.grep(@cops) : cops).first(3)
      cell = shown.map { |c| "`#{c}`" }.join(', ')
      hidden = cops.size - shown.size
      hidden.positive? ? "#{cell} +#{hidden}" : cell
    end

    def pr_ref(pr)
      pr.to_s.include?('#') ? "`#{pr}`" : "`rubocop##{pr}`"
    end

    def truncate(signature)
      signature.length > 90 ? "#{signature[0, 90]}…" : signature
    end
  end
end
