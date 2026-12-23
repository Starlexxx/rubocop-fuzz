# frozen_string_literal: true

require 'spec_helper'
require 'tmpdir'

RSpec.describe RuboCopFuzz::Triage do
  let(:findings) do
    [
      { 'type' => 'loop', 'cops' => %w[Style/A Style/B],
        'signature' => 'loop:Style/A+Style/B', 'file' => 'a.rb' },
      { 'type' => 'loop', 'cops' => %w[Style/A Style/B],
        'signature' => 'loop:Style/A+Style/B', 'file' => 'b.rb' },
      { 'type' => 'loop', 'cops' => %w[Style/C],
        'signature' => 'loop:Style/C', 'file' => 'c.rb' },
      { 'type' => 'broken_autocorrect', 'cops' => %w[Style/D],
        'signature' => 'syntax:boom', 'file' => 'd.rb' }
    ]
  end

  let(:known_yaml) do
    <<~YAML
      - pr: 100
        status: open
        note: A vs B loop
        signatures:
          - 'loop:Style/A+Style/B'
      - pr: 200
        status: merged
        note: boom fix
        signature_regex: 'syntax:boom'
    YAML
  end

  def triage
    Dir.mktmpdir do |dir|
      path = File.join(dir, 'known_issues.yml')
      File.write(path, known_yaml)
      return described_class.new(findings, known_path: path)
    end
  end

  it 'splits findings into new, known, and regression buckets' do
    buckets = triage.buckets

    expect(buckets[:new].map { |g| g[:signature] }).to eq(['loop:Style/C'])
    expect(buckets[:known].map { |g| g[:signature] }).to eq(['loop:Style/A+Style/B'])
    expect(buckets[:regression].map { |g| g[:signature] }).to eq(['syntax:boom'])
  end

  it 'counts distinct files per group' do
    group = triage.buckets[:known].first

    expect(group[:count]).to eq(2)
    expect(group[:files]).to contain_exactly('a.rb', 'b.rb')
  end

  it 'renders all sections in the body' do
    body = triage.body

    expect(body).to include('1 new, 1 regression(s), 1 known with open PRs')
    expect(body).to include('## New')
    expect(body).to include('## Regressions')
    expect(body).to include('`rubocop#100`')
    expect(body).to include('`rubocop#200`')
    expect(body).not_to include('github.com')
  end

  context 'when an entry lists `cops`' do
    let(:known_yaml) do
      <<~YAML
        - pr: 300
          status: open
          note: only with Style/E
          signatures:
            - 'syntax:boom'
          cops:
            - Style/E
      YAML
    end

    it 'does not match a finding missing one of them' do
      expect(triage.buckets[:new].map { |g| g[:signature] }).to include('syntax:boom')
    end
  end

  context 'when an entry requires the exact set of cops' do
    let(:exact) { true }

    let(:known_yaml) do
      <<~YAML
        - pr: 300
          status: open
          signatures: ['syntax:boom']
          cops: [Style/B, Style/A]
          #{'exact_cops: true' if exact}
      YAML
    end

    let(:findings) do
      [%w[Style/A Style/B], %w[Style/A Style/B Style/C]].map do |cops|
        { 'type' => 'broken_autocorrect', 'cops' => cops, 'signature' => 'syntax:boom' }
      end
    end

    it 'ignores order but leaves a finding with an extra cop for review' do
      buckets = triage.buckets

      expect(buckets[:known].map { |g| g[:cops] }).to eq([%w[Style/A Style/B]])
      expect(buckets[:new].map { |g| g[:cops] }).to eq([%w[Style/A Style/B Style/C]])
    end

    context 'without the exact_cops option' do
      let(:exact) { false }

      it 'keeps matching supersets by default' do
        expect(triage.buckets[:known].size).to eq(2)
      end
    end
  end

  it 'treats everything as new without a known file' do
    triage = described_class.new(findings, known_path: nil)

    expect(triage.buckets[:new].size).to eq(3)
  end

  context 'when an entry points at a plugin PR' do
    let(:known_yaml) do
      <<~YAML
        - pr: rubocop-performance#123
          status: open
          note: plugin loop
          signatures:
            - 'loop:Style/C'
      YAML
    end

    it 'renders the repo-qualified reference' do
      expect(triage.body).to include('`rubocop-performance#123`')
      expect(triage.body).not_to include('rubocop#rubocop-performance')
    end
  end

  context 'with a cops filter' do
    it 'keeps only groups with a matching cop' do
      triage = described_class.new(findings, known_path: nil, cops: /^Style\/C/)

      expect(triage.grouped.map { |g| g[:signature] }).to eq(['loop:Style/C'])
      expect(triage.body).to include('1 finding(s), 1 unique group(s)')
      expect(triage.body).to include('| loop | `Style/C` | `loop:Style/C` |')
    end

    it 'counts the cops hidden by the filter' do
      triage = described_class.new(findings, known_path: nil, cops: /^Style\/A/)

      expect(triage.body).to include('| loop | `Style/A` +1 | `loop:Style/A+Style/B` |')
    end
  end

  context 'with an exclude cops filter' do
    it 'keeps only groups without a matching cop' do
      triage = described_class.new(findings, known_path: nil, exclude_cops: /^Style\/[AB]/)

      expect(triage.grouped.map { |g| g[:signature] }).to contain_exactly('loop:Style/C', 'syntax:boom')
    end
  end
end
