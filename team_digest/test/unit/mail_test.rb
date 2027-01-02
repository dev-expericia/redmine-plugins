# frozen_string_literal: true

require File.expand_path('../../../../test/test_helper', __dir__)
require File.expand_path('../team_digest_test_data', __dir__)

class TeamDigestMailTest < ActiveSupport::TestCase
  include TeamDigestTestData

  HEADINGS = ['Completed', 'Resolved (awaiting check)', 'Rejected', 'Reopened', 'Waiting to be checked',
              'Open tickets'].freeze

  setup { setup_digest_data }
  teardown { User.current = nil }

  def split(**overrides)
    { awaiting_status_ids: [status('Resolved').id.to_s], rejected_status_ids: [status('Rejected').id.to_s],
      show_reopened: '1' }.merge(overrides)
  end

  def send_digest(**settings)
    deliveries.clear
    with_digest_settings(**settings) { TeamDigest::Run.new(now: Time.current, out: StringIO.new).call }
    deliveries.sole
  end

  # [heading, count] in the order they appear.
  def text_headings(text) = text.scan(/^== (.+) \((\d+)\) ==\r?$/).map { |name, count| [name, count.to_i] }

  def html_headings(html)
    Nokogiri::HTML(html).css('h2').map { |node| node.text.match(/\A(.+) \((\d+)\)\z/).captures }
                        .map { |name, count| [name, count.to_i] }
  end

  # The HTML from one heading up to the next.
  def html_section(html, heading)
    first = Nokogiri::HTML(html).css('h2').find { |node| node.text.start_with?("#{heading} (") }
    return '' unless first

    following = first.xpath('following-sibling::*').take_while { |node| node.name != 'h2' }
    [first, *following].map(&:to_html).join
  end

  def text_section(text, heading)
    text[/^== #{Regexp.escape(heading)} \(.*?(?=^== |\z)/m].to_s
  end

  def one_of_each
    @checked = ticket('Checked', assigned_to: @asha)
    move(@checked, 'Closed', by: @ben)
    @waiting = ticket('To check', assigned_to: @asha)
    move(@waiting, 'Resolved', by: @ben)
    @turned_down = ticket('Turned down')
    move(@turned_down, 'Rejected', by: @asha)
    @back = ticket('Came back')
    move(@back, 'Closed', by: @asha, on: '2027-03-09 10:00')
    move(@back, 'Feedback', by: @ben)
  end

  def test_defaults_leave_the_mail_unchanged
    open = ticket('Still open', assigned_to: @asha)
    move(ticket('Turned down'), 'Rejected', by: @asha)
    back = ticket('Came back', assigned_to: @asha)
    move(back, 'Closed', by: @asha, on: '2027-03-09 10:00')
    move(back, 'Feedback', by: @ben)

    mail = send_digest

    assert_equal 'Team digest 03/10/2027: 1 completed, 2 open', mail.subject
    text, html = bodies(mail)
    assert_equal [['Completed', 1], ['Open tickets', 2]], text_headings(text)
    assert_equal [['Completed', 1], ['Open tickets', 2]], html_headings(html)
    assert_not_includes html, '<table width'
    assert_includes text, "Asha Example (2)\n  ##{open.id} Still open | Alpha | 9 days\n"
  end

  def test_each_section_appears_in_both_parts
    one_of_each

    text, html = bodies(send_digest(**split))

    expected = HEADINGS.zip([1, 1, 1, 1, 1, 2])
    assert_equal expected, text_headings(text)
    assert_equal expected, html_headings(html)
    { 'Completed' => [@checked, 'Ben Example'], 'Resolved (awaiting check)' => [@waiting, 'Ben Example'],
      'Rejected' => [@turned_down, 'Asha Example'], 'Reopened' => [@back, 'Ben Example'] }.each do |heading, (issue, who)|
      [text_section(text, heading), html_section(html, heading)].each do |section|
        [who, issue.subject, 'Alpha', "/issues/#{issue.id}"].each { |part| assert_includes section, part, heading }
      end
    end
    assert_includes text_section(text, 'Waiting to be checked'), 'Asha Example: 1'
    assert_no_match(/translation[ _]missing/i, text + html)
  end

  def test_empty_new_sections_are_left_out_and_the_old_two_stay
    ticket('Still open')

    text, html = bodies(send_digest(**split))

    assert_equal [['Completed', 0], ['Open tickets', 1]], text_headings(text)
    assert_equal [['Completed', 0], ['Open tickets', 1]], html_headings(html)
    assert_includes html, 'Nothing was completed.'
  end

  def test_the_reader_is_told_why_they_got_a_mail_without_open_tickets
    move(ticket('Turned down'), 'Rejected', by: @asha)

    bodies(send_digest(**split)).each { |body| assert_includes body, 'Turned down' }
  end

  def test_subject_counts_awaiting_check
    one_of_each

    assert_equal 'Team digest 03/10/2027: 1 completed, 1 awaiting check, 2 open', send_digest(**split).subject
    reset_period
    assert_equal 'Team digest 03/10/2027: 2 completed, 2 open',
                 send_digest(show_reopened: '1').subject
  end

  def test_a_test_mail_is_marked_when_awaiting_check_is_counted
    one_of_each

    with_digest_settings(**split) do
      TeamDigest::Run.new(now: Time.current, out: StringIO.new, test_to: @reader.mail).call
    end

    assert_equal '[TEST] Team digest 03/10/2027: 1 completed, 1 awaiting check, 2 open', deliveries.sole.subject
  end

  def test_waiting_bars_are_table_cells_with_numbers
    resolved = status('Resolved')
    4.times { ticket('Nobody', status: resolved) }
    2.times { ticket('Ben', assigned_to: @ben, status: resolved) }
    ticket('Asha', assigned_to: @asha, status: resolved)

    text, html = bodies(send_digest(**split))

    rows = Nokogiri::HTML(html).css('table.team-digest-waiting > tr')
    assert_equal [['Ben Example', '2'], ['Asha Example', '1'], ['Unassigned', '4']],
                 rows.map { |row| row.xpath('./td').first(2).map { |cell| cell.text.strip } }
    assert_equal %w[50% 25% 100%], rows.map { |row| row.at_css('td[bgcolor]')['style'][/width: *(\d+%)/, 1] }
    rows.each { |row| assert_match(/background-color: *#\h{6}/, row.at_css('td[bgcolor]')['style']) }
    assert_no_match(/<(img|svg)/i, html_section(html, 'Waiting to be checked'))
    assert_equal ['Ben Example: 2', 'Asha Example: 1', 'Unassigned: 4'],
                 text_section(text, 'Waiting to be checked').lines.map(&:strip).compact_blank.drop(1)
  end

  def test_the_period_line_does_not_speak_of_completed_when_there_are_other_sections
    ticket('Still open')
    span = '03/10/2027 00:00 to 03/10/2027 18:00 (Tokyo).'
    [{ awaiting_status_ids: [status('Resolved').id.to_s] }, { rejected_status_ids: [status('Rejected').id.to_s] },
     { show_reopened: '1' }].each do |setting|
      reset_period

      bodies(with_settings(time_format: '%H:%M') { send_digest(**setting) }).each do |body|
        assert_includes body, "Period: #{span}", setting
        assert_not_includes body, 'Completed from', setting
      end
    end
    reset_period
    bodies(send_digest).each { |body| assert_includes body, "Completed from #{span}" }
  end

  def test_a_small_waiting_bar_is_at_least_one_percent_wide
    TeamDigest::Report.any_instance.stubs(:waiting).returns([['Ben Example', 300], ['Asha Example', 1]])
    ticket('Still open')

    _, html = bodies(send_digest(**split))

    rows = Nokogiri::HTML(html).css('table.team-digest-waiting > tr')
    assert_equal %w[100% 1%], rows.map { |row| row.at_css('td[bgcolor]')['style'][/width: *(\d+%)/, 1] }
  end

  # Pins every line, so that a template edit cannot move the blank lines unnoticed.
  def test_the_whole_text_body_with_default_settings
    old = ticket('Older', assigned_to: @asha, opened: '2027-02-08 12:00')
    newer = ticket('Newer', assigned_to: @asha, opened: '2027-03-09 12:00')
    ticket('Over the cap', assigned_to: @asha, opened: '2027-03-09 13:00')
    nobody = ticket('Nobody has it', opened: '2027-03-10 09:00')
    one = ticket('One')
    move(one, 'Closed', by: @asha)
    two = ticket('Two', project: @child)
    move(two, 'Closed', by: @ben)

    mail = with_settings(date_format: '%Y-%m-%d', emails_header: '', emails_footer: '', host_name: 'example.test',
                         protocol: 'http') { send_digest(per_person_cap: '2') }

    link = ->(issue) { "  http://example.test/issues/#{issue.id}" }
    expected = [
      'Completed from 2027-03-10 00:00 to 2027-03-10 18:00 (Tokyo).',
      '',
      '== Completed (2) ==',
      '',
      'Asha Example (1)',
      "  ##{one.id} One | Alpha",
      link.(one),
      '',
      'Ben Example (1)',
      "  ##{two.id} Two | Alpha child",
      link.(two),
      '',
      '== Open tickets (4) ==',
      '',
      'Asha Example (3)',
      "  ##{old.id} Older | Alpha | 30 days",
      link.(old),
      "  ##{newer.id} Newer | Alpha | 1 day",
      link.(newer),
      '  and 1 more',
      '',
      'Unassigned (1)',
      "  ##{nobody.id} Nobody has it | Alpha | 0 days",
      link.(nobody)
    ]
    assert_equal expected.join("\n"), mail.text_part.decoded.gsub("\r\n", "\n").strip
  end

  def test_ticket_subjects_and_names_are_escaped_in_html
    one_of_each
    Issue.where(id: [@waiting.id, @turned_down.id, @back.id]).update_all(subject: '<script>x</script>')
    @asha.update_columns(firstname: '<b>Asha')

    text, html = bodies(send_digest(**split))

    ['Resolved (awaiting check)', 'Rejected', 'Reopened'].each do |heading|
      assert_includes html_section(html, heading), '&lt;script&gt;', heading
    end
    assert_includes html_section(html, 'Waiting to be checked'), '&lt;b&gt;Asha'
    assert_not_includes html, '<script>'
    assert_not_includes html, '<b>Asha'
    assert_includes text, '<script>x</script>'
  end

  private

  def reset_period
    user = User.find(@reader.id)
    user.pref.others.delete(:team_digest_last_run)
    user.pref.save!
  end
end
