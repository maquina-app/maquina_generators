class Assistant::Tools::SearchGuide < Assistant::Tool
  description "Searches the app's guide. Returns the id, title and an excerpt of the sections that mention the words."
  parameter :query, description: "The words to look for"

  def execute(query:)
    sections = Assistant::Guide.search(query)
    return {results: [], note: "Nothing in the guide matches."} if sections.empty?

    {results: sections.map { {id: cite(it.id), title: it.title, excerpt: it.text.truncate(300)} }}
  end
end
